// A blind relay between one Mac and its paired phone.
//
// GET /r/<room>?role=mac|phone upgrades to a WebSocket. Each room is a Durable
// Object that forwards binary messages from one role to the other. Clients
// encrypt end to end, so all it ever sees is ciphertext; it stores nothing and
// never logs payloads. The only messages it writes itself are {"peer":"up"} and
// {"peer":"down"}, so each side knows when the other is there.

import { DurableObject } from "cloudflare:workers";

interface Env {
  ROOMS: DurableObjectNamespace<Room>;
  // Optional so a deployment without the binding still runs, just unthrottled.
  CONNECTS?: RateLimit;
}

type Role = "mac" | "phone";

const ROOM = /^[0-9a-f]{64}$/;
const MAX_MESSAGE = 1 << 20;
const MAX_PHONES = 1;

// Per-socket budgets: a burst allowance that refills at a steady rate.
const MESSAGES = { burst: 500, perSecond: 50 };
const BYTES = { burst: 32 << 20, perSecond: (20 << 20) / 60 };

// Sockets in a room with no client messages for this long are closed.
const IDLE_MS = 24 * 60 * 60 * 1000;
// How often a socket's last-activity time is saved so it survives hibernation.
const TOUCH_MS = 60 * 1000;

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
    const match = url.pathname.match(/^\/r\/([^/]*)$/);
    if (!match) return new Response("Not found", { status: 404 });

    const ip = req.headers.get("CF-Connecting-IP") ?? "unknown";
    if (env.CONNECTS && !(await env.CONNECTS.limit({ key: ip })).success) {
      return new Response("Too many connections", { status: 429, headers: { "Retry-After": "60" } });
    }

    const room = match[1];
    const role = url.searchParams.get("role");
    if (!ROOM.test(room) || !isRole(role)) return new Response("Bad room or role", { status: 400 });
    if (req.method !== "GET" || req.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
      return new Response("Expected a WebSocket", { status: 426 });
    }
    return env.ROOMS.get(env.ROOMS.idFromName(room)).fetch(req);
  },
} satisfies ExportedHandler<Env>;

interface Attachment {
  joined: number;
  seen: number;
}

class Bucket {
  private level: number;
  private at = Date.now();

  constructor(private readonly limit: { burst: number; perSecond: number }) {
    this.level = limit.burst;
  }

  take(amount: number): boolean {
    const now = Date.now();
    this.level = Math.min(this.limit.burst, this.level + ((now - this.at) / 1000) * this.limit.perSecond);
    this.at = now;
    if (this.level < amount) return false;
    this.level -= amount;
    return true;
  }
}

interface Budget {
  messages: Bucket;
  bytes: Bucket;
}

export class Room extends DurableObject<Env> {
  // In memory only; after hibernation a socket starts with a full budget,
  // which is fine since it was idle.
  private budgets = new WeakMap<WebSocket, Budget>();

  async fetch(req: Request): Promise<Response> {
    const role = new URL(req.url).searchParams.get("role");
    if (!isRole(role)) return new Response("Bad role", { status: 400 });

    if (role === "mac") {
      // A new mac replaces the old one, say after the app restarts.
      for (const ws of this.ctx.getWebSockets("mac")) ws.close(4000, "Replaced");
    } else {
      // Make room by dropping the oldest phones; a dead socket can linger a while.
      const phones = this.ctx.getWebSockets("phone").sort((a, b) => attachment(a).joined - attachment(b).joined);
      for (const ws of phones.slice(0, Math.max(0, phones.length - MAX_PHONES + 1))) ws.close(4001, "Too many phones");
    }

    const { 0: client, 1: server } = new WebSocketPair();
    this.ctx.acceptWebSocket(server, [role]);
    const now = Date.now();
    server.serializeAttachment({ joined: now, seen: now } satisfies Attachment);

    if ((await this.ctx.storage.getAlarm()) === null) await this.ctx.storage.setAlarm(now + IDLE_MS);

    const peers = this.ctx.getWebSockets(other(role));
    if (peers.length > 0) {
      server.send(UP);
      for (const ws of peers) safeSend(ws, UP);
    }
    return new Response(null, { status: 101, webSocket: client });
  }

  async webSocketMessage(ws: WebSocket, message: ArrayBuffer | string): Promise<void> {
    if (typeof message === "string") {
      ws.close(1003, "Binary only");
      return;
    }
    if (message.byteLength > MAX_MESSAGE) {
      ws.close(1009, "Message too big");
      return;
    }
    let budget = this.budgets.get(ws);
    if (!budget) {
      budget = { messages: new Bucket(MESSAGES), bytes: new Bucket(BYTES) };
      this.budgets.set(ws, budget);
    }
    if (!budget.messages.take(1)) {
      ws.close(4008, "Too many messages");
      return;
    }
    if (!budget.bytes.take(message.byteLength)) {
      ws.close(4009, "Too much data");
      return;
    }
    touch(ws);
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

  // Closes sockets idle past IDLE_MS, then waits for the next one that could be.
  async alarm(): Promise<void> {
    const now = Date.now();
    let next = Infinity;
    for (const ws of this.ctx.getWebSockets()) {
      const seen = attachment(ws).seen;
      if (now - seen >= IDLE_MS) {
        try {
          ws.close(4002, "Idle");
        } catch {
          // Already closed.
        }
      } else {
        next = Math.min(next, seen + IDLE_MS);
      }
    }
    if (next !== Infinity) await this.ctx.storage.setAlarm(next);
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

function attachment(ws: WebSocket): Attachment {
  const a = ws.deserializeAttachment() as Partial<Attachment> | null;
  return { joined: a?.joined ?? 0, seen: a?.seen ?? a?.joined ?? 0 };
}

function touch(ws: WebSocket) {
  const a = attachment(ws);
  const now = Date.now();
  if (now - a.seen >= TOUCH_MS) ws.serializeAttachment({ ...a, seen: now } satisfies Attachment);
}

function safeSend(ws: WebSocket, data: string | ArrayBuffer) {
  try {
    ws.send(data);
  } catch {
    // The socket is closing; its close handler tidies up.
  }
}
