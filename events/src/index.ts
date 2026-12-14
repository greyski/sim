// Receives anonymous diagnostic events.
//
// POST /e with {"install","app","version","os","events":[{"name","at","props"}]}
// stores each event as a row. Nothing can be read back over HTTP; the rows are
// queried with `wrangler d1 execute`. The client's address is used only for
// rate limiting and is never stored. At most DAILY_CAP events are kept per day,
// and a daily cron deletes rows older than KEEP_DAYS.

interface Env {
  DB: D1Database;
  // Optional so a deployment without the binding still runs, just unthrottled.
  POSTS?: RateLimit;
}

const MAX_BODY = 64 << 10;
const MAX_EVENTS = 100;
const MAX_PROPS = 12;
const DAILY_CAP = 20000;
const KEEP_DAYS = 90;
const INSTALL = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const NAME = /^[a-z][a-z0-9_.]{0,63}$/;
const LABEL = /^[A-Za-z0-9 ._()+-]{1,40}$/;
const TIME = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z$/;

interface Row {
  at: string;
  name: string;
  props: string;
}

function label(v: unknown): string | null {
  return typeof v === "string" && LABEL.test(v) ? v : null;
}

// Keeps short string, number and boolean values under simple keys; drops the rest.
function cleanProps(v: unknown): Record<string, string | number | boolean> {
  const out: Record<string, string | number | boolean> = {};
  if (typeof v !== "object" || v === null || Array.isArray(v)) return out;
  for (const [k, x] of Object.entries(v).slice(0, MAX_PROPS)) {
    if (!NAME.test(k)) continue;
    if (typeof x === "string") out[k] = x.slice(0, 300);
    else if (typeof x === "boolean" || (typeof x === "number" && Number.isFinite(x))) out[k] = x;
  }
  return out;
}

function rows(v: unknown): Row[] | null {
  if (!Array.isArray(v) || v.length === 0 || v.length > MAX_EVENTS) return null;
  const out: Row[] = [];
  for (const e of v) {
    if (typeof e !== "object" || e === null) return null;
    const { name, at, props } = e as Record<string, unknown>;
    if (typeof name !== "string" || !NAME.test(name)) return null;
    if (typeof at !== "string" || !TIME.test(at)) return null;
    out.push({ at, name, props: JSON.stringify(cleanProps(props)) });
  }
  return out;
}

export default {
  async fetch(req: Request, env: Env): Promise<Response> {
    const url = new URL(req.url);
    if (url.pathname !== "/e") return new Response("not found", { status: 404 });
    if (req.method !== "POST") return new Response("method not allowed", { status: 405 });

    const ip = req.headers.get("cf-connecting-ip") ?? "unknown";
    if (env.POSTS && !(await env.POSTS.limit({ key: ip })).success) {
      return new Response("slow down", { status: 429 });
    }
    if (Number(req.headers.get("content-length") ?? 0) > MAX_BODY) {
      return new Response("too large", { status: 413 });
    }
    const text = await req.text();
    if (text.length > MAX_BODY) return new Response("too large", { status: 413 });

    let body: Record<string, unknown>;
    try {
      const parsed: unknown = JSON.parse(text);
      if (typeof parsed !== "object" || parsed === null) throw new Error("shape");
      body = parsed as Record<string, unknown>;
    } catch {
      return new Response("bad json", { status: 400 });
    }
    const install = typeof body.install === "string" && INSTALL.test(body.install) ? body.install : null;
    const app = label(body.app), version = label(body.version), os = label(body.os);
    const events = rows(body.events);
    if (!install || !app || !version || !os || !events) return new Response("bad event", { status: 400 });

    const received = new Date().toISOString();
    const today = await env.DB.prepare(
      "INSERT INTO days (day, n) VALUES (?, ?) ON CONFLICT (day) DO UPDATE SET n = n + excluded.n RETURNING n",
    ).bind(received.slice(0, 10), events.length).first<{ n: number }>();
    if (!today || today.n > DAILY_CAP) return new Response("full for today", { status: 429 });
    const insert = env.DB.prepare(
      "INSERT INTO events (received, at, install, app, version, os, name, props) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
    );
    await env.DB.batch(events.map((e) => insert.bind(received, e.at, install, app, version, os, e.name, e.props)));
    return new Response(null, { status: 204 });
  },

  async scheduled(_event: ScheduledController, env: Env): Promise<void> {
    const cutoff = new Date(Date.now() - KEEP_DAYS * 24 * 60 * 60 * 1000).toISOString();
    await env.DB.batch([
      env.DB.prepare("DELETE FROM events WHERE received < ?").bind(cutoff),
      env.DB.prepare("DELETE FROM days WHERE day < ?").bind(cutoff.slice(0, 10)),
    ]);
  },
} satisfies ExportedHandler<Env>;
