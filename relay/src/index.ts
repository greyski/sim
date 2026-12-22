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
  // Apple push, all four or none: the .p8 key's text (a secret), its key id,
  // the team id, and the phone app's bundle id. Without them the relay doesn't push.
  APNS_KEY?: string;
  APNS_KEY_ID?: string;
  APNS_TEAM?: string;
  APNS_TOPIC?: string;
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
const PUSH_ON = JSON.stringify({ push: "on" });
const PUSH_GONE = JSON.stringify({ push: "gone" });

// Pushes per Mac socket: a few at once, then one every few seconds.
const PUSHES = { burst: 10, perSecond: 1 / 5 };
const SEALED = /^[A-Za-z0-9+/]{16,1024}={0,2}$/;
const TOKEN = /^[0-9a-f]{64,200}$/;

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
  pushes: Bucket;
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
    if (role === "mac" && canPush(this.env)) server.send(PUSH_ON);

    if ((await this.ctx.storage.getAlarm()) === null) await this.ctx.storage.setAlarm(now + IDLE_MS);

    const peers = this.ctx.getWebSockets(other(role));
    if (peers.length > 0) {
      server.send(UP);
      for (const ws of peers) safeSend(ws, UP);
    }
    return new Response(null, { status: 101, webSocket: client });
  }

  async webSocketMessage(ws: WebSocket, message: ArrayBuffer | string): Promise<void> {
    const budget = this.budget(ws);
    if (typeof message === "string") {
      // The only text a client may send: a Mac asking for a push.
      if (roleOf(this.ctx, ws) !== "mac" || message.length > 2048) {
        ws.close(1003, "Binary only");
        return;
      }
      touch(ws);
      if (budget.pushes.take(1)) await this.push(ws, message);
      return;
    }
    if (message.byteLength > MAX_MESSAGE) {
      ws.close(1009, "Message too big");
      return;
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

  private budget(ws: WebSocket): Budget {
    let budget = this.budgets.get(ws);
    if (!budget) {
      budget = { messages: new Bucket(MESSAGES), bytes: new Bucket(BYTES), pushes: new Bucket(PUSHES) };
      this.budgets.set(ws, budget);
    }
    return budget;
  }

  // {"notify": <sealed, base64>, "token": <device token>, "env": "sandbox" | "production"}.
  // The note stays sealed: the phone opens it to show the buddy's name.
  private async push(ws: WebSocket, message: string) {
    if (!canPush(this.env)) return;
    let req: { notify?: unknown; token?: unknown; env?: unknown };
    try {
      req = JSON.parse(message);
    } catch {
      return;
    }
    const { notify, token, env } = req;
    if (typeof notify !== "string" || !SEALED.test(notify)) return;
    if (typeof token !== "string" || !TOKEN.test(token)) return;
    const host = env === "sandbox" ? "api.sandbox.push.apple.com" : "api.push.apple.com";
    const payload = {
      aps: { alert: { title: "SIM", body: "A buddy is done." }, sound: "default", "mutable-content": 1 },
      s: notify,
    };
    try {
      const res = await fetch(`https://${host}/3/device/${token}`, {
        method: "POST",
        headers: {
          authorization: `bearer ${await providerToken(this.env)}`,
          "apns-push-type": "alert",
          "apns-priority": "10",
          "apns-topic": this.env.APNS_TOPIC!,
        },
        body: JSON.stringify(payload),
      });
      if (res.ok) return;
      const reason = ((await res.json().catch(() => ({}))) as { reason?: string }).reason ?? "";
      console.log(`push failed: ${res.status} ${reason}`);
      if (res.status === 410 || reason === "BadDeviceToken" || reason === "DeviceTokenNotForTopic") safeSend(ws, PUSH_GONE);
    } catch (e) {
      console.log(`push failed: ${e}`);
    }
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

function canPush(env: Env): boolean {
  return !!(env.APNS_KEY && env.APNS_KEY_ID && env.APNS_TEAM && env.APNS_TOPIC);
}

// Apple wants a fresh provider token at least hourly but no more than every 20 minutes.
let provider: { token: string; at: number } | undefined;

async function providerToken(env: Env): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (provider && now - provider.at < 40 * 60) return provider.token;
  const head = b64url(JSON.stringify({ alg: "ES256", kid: env.APNS_KEY_ID }));
  const claims = b64url(JSON.stringify({ iss: env.APNS_TEAM, iat: now }));
  const der = Uint8Array.from(atob(env.APNS_KEY!.replace(/-----[^-]+-----|\s/g, "")), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  // WebCrypto signs as raw r||s, the form JWTs use.
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(`${head}.${claims}`));
  provider = { token: `${head}.${claims}.${b64url(new Uint8Array(sig))}`, at: now };
  return provider.token;
}

function b64url(data: string | Uint8Array): string {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : data;
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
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
