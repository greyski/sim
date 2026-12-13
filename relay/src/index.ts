// A blind relay between one Mac and its paired phones.
//
// GET /r/<room>?role=mac|phone upgrades to a WebSocket. Each room is a Durable
// Object that forwards binary messages from one role to the other. Clients
// encrypt end to end, so all it ever sees is ciphertext; it stores nothing and
// never logs payloads. The only messages it writes itself are {"peer":"up"} and
// {"peer":"down"}, so each side knows when the other is there.

import { DurableObject } from "cloudflare:workers";

interface Env {
  ROOMS: DurableObjectNamespace<Room>;
}

type Role = "mac" | "phone";

const ROOM = /^[0-9a-f]{64}$/;
const MAX_MESSAGE = 1 << 20;
const MAX_PHONES = 1;

const UP = JSON.stringify({ peer: "up" });
const DOWN = JSON.stringify({ peer: "down" });

function isRole(r: string | null): r is Role {
  return r === "mac" || r === "phone";
}

function other(r: Role): Role {
  return r === "mac" ? "phone" : "mac";
}

export default {
  async fetch(req: Request, env: Env): Promise<Response> {
    const url = new URL(req.url);
    const match = url.pathname.match(/^\/r\/([^/]+)$/);
    if (!match) return new Response("Not found", { status: 404 });
    const room = match[1];
    const role = url.searchParams.get("role");
    if (!ROOM.test(room) || !isRole(role)) return new Response("Bad room or role", { status: 400 });
    if (req.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
      return new Response("Expected a WebSocket", { status: 426 });
    }
    return env.ROOMS.get(env.ROOMS.idFromName(room)).fetch(req);
  },
} satisfies ExportedHandler<Env>;

export class Room extends DurableObject<Env> {
  async fetch(req: Request): Promise<Response> {
    const role = new URL(req.url).searchParams.get("role");
    if (!isRole(role)) return new Response("Bad role", { status: 400 });

    if (role === "mac") {
      // A new mac replaces the old one, say after the app restarts.
      for (const ws of this.ctx.getWebSockets("mac")) ws.close(4000, "Replaced");
    } else {
      // Make room by dropping the oldest phones; a dead socket can linger a while.
      const phones = this.ctx.getWebSockets("phone").sort((a, b) => joined(a) - joined(b));
      for (const ws of phones.slice(0, Math.max(0, phones.length - MAX_PHONES + 1))) ws.close(4001, "Too many phones");
    }

    const { 0: client, 1: server } = new WebSocketPair();
    this.ctx.acceptWebSocket(server, [role]);
    server.serializeAttachment({ joined: Date.now() });

    const peers = this.ctx.getWebSockets(other(role));
    if (peers.length > 0) {
      server.send(UP);
      for (const ws of peers) safeSend(ws, UP);
    }
    return new Response(null, { status: 101, webSocket: client });
  }

  async webSocketMessage(ws: WebSocket, message: ArrayBuffer | string): Promise<void> {
    if (typeof message === "string") return;
    if (message.byteLength > MAX_MESSAGE) {
      ws.close(1009, "Message too big");
      return;
    }
    for (const peer of this.ctx.getWebSockets(other(roleOf(this.ctx, ws)))) safeSend(peer, message);
  }

  async webSocketClose(ws: WebSocket, code: number): Promise<void> {
    this.left(ws);
    try {
      ws.close(code === 1005 || code === 1006 ? 1000 : code, "Bye");
    } catch {
      // Already closed.
    }
  }

  async webSocketError(ws: WebSocket): Promise<void> {
    this.left(ws);
  }

  // Tells the other side once the last socket of a role is gone.
  private left(ws: WebSocket) {
    const role = roleOf(this.ctx, ws);
    const stillHere = this.ctx
      .getWebSockets(role)
      .some((s) => s !== ws && s.readyState === WebSocket.OPEN);
    if (stillHere) return;
    for (const peer of this.ctx.getWebSockets(other(role))) safeSend(peer, DOWN);
  }
}

function roleOf(ctx: DurableObjectState, ws: WebSocket): Role {
  return ctx.getTags(ws)[0] === "mac" ? "mac" : "phone";
}

function joined(ws: WebSocket): number {
  return (ws.deserializeAttachment() as { joined?: number } | null)?.joined ?? 0;
}

function safeSend(ws: WebSocket, data: string | ArrayBuffer) {
  try {
    ws.send(data);
  } catch {
    // The socket is closing; its close handler tidies up.
  }
}
