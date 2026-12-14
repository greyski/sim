// Posts good and bad batches to an events endpoint: node smoke.mjs https://host/e
const url = process.argv[2];
if (!url) { console.error("usage: node smoke.mjs https://host/e"); process.exit(2); }

const base = { install: "00000000-0000-4000-8000-000000000000", app: "smoke", version: "0.0.0", os: "test" };
const event = { name: "smoke.test", at: new Date().toISOString().replace(/\.\d+Z$/, "Z"), props: { ok: true, n: 1, note: "hello" } };
const cases = [
  ["accepts a batch", "POST", { ...base, events: [event] }, 204],
  ["rejects a bad install id", "POST", { ...base, install: "nope", events: [event] }, 400],
  ["rejects a bad event name", "POST", { ...base, events: [{ ...event, name: "Bad Name" }] }, 400],
  ["rejects an empty batch", "POST", { ...base, events: [] }, 400],
  ["rejects an oversize body", "POST", { ...base, events: [{ ...event, props: { note: "x".repeat(70000) } }] }, 413],
  ["rejects GET", "GET", null, 405],
];

let failed = 0;
for (const [title, method, body, want] of cases) {
  const res = await fetch(url, { method, body: body ? JSON.stringify(body) : undefined, headers: { "content-type": "application/json" } });
  const ok = res.status === want;
  if (!ok) failed++;
  console.log(`${ok ? "pass" : "FAIL"}  ${title} (${res.status}, want ${want})`);
}
process.exit(failed ? 1 : 0);
