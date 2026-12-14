// Pokes a running relay and checks forwarding, peer notes and every limit.
// Usage: node smoke.mjs [ws://127.0.0.1:8787]
// The connection rate check runs last; it locks this IP out for a minute.
const base = process.argv[2] ?? "ws://127.0.0.1:8787";
const http = base.replace(/^ws/, "http");
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
let failures = 0;
const check = (ok, what) => {
  console.log(`${ok ? "ok  " : "FAIL"} ${what}`);
  if (!ok) failures++;
};

let n = 0;
const freshRoom = () => (n++).toString(16).padStart(8, "0").repeat(8);

const open = (room, role) => {
  const ws = new WebSocket(`${base}/r/${room}?role=${role}`);
  ws.binaryType = "arraybuffer";
  ws.saw = [];
  ws.closed = new Promise((r) => ws.addEventListener("close", (e) => r(e.code)));
  ws.onmessage = (e) => ws.saw.push(typeof e.data === "string" ? e.data : `binary ${e.data.byteLength}`);
  return new Promise((r, j) => {
    ws.onopen = () => r(ws);
    ws.onerror = () => j(new Error(`${role} failed to connect`));
  });
};

const pair = async () => {
  const room = freshRoom();
  const mac = await open(room, "mac");
  const phone = await open(room, "phone");
  await wait(200);
  return { mac, phone };
};

const closedWithin = (ws, ms) => Promise.race([ws.closed, wait(ms).then(() => null)]);

// Normal relay.
{
  const { mac, phone } = await pair();
  phone.send(new Uint8Array(1000));
  mac.send(new Uint8Array(10));
  phone.send(new Uint8Array(1 << 20));
  await wait(500);
  check(mac.saw.join() === `{"peer":"up"},binary 1000,binary ${1 << 20}`, `mac saw ${mac.saw.join(" | ")}`);
  check(phone.saw.join() === `{"peer":"up"},binary 10`, `phone saw ${phone.saw.join(" | ")}`);
  phone.close();
  await wait(300);
  check(mac.saw.at(-1) === `{"peer":"down"}`, "mac told the phone left");
  mac.close();
}

// A second phone replaces the first.
{
  const { mac, phone } = await pair();
  const room = new URL(phone.url).pathname.split("/")[2];
  const second = await open(room, "phone");
  // Locally the close frame can lag until the room hibernates (~10 s).
  const code = await closedWithin(phone, 20000);
  check(code === 4001, `second phone replaces the first (${code}, want 4001)`);
  second.close();
  mac.close();
}

// Oversize message.
{
  const { mac, phone } = await pair();
  phone.send(new Uint8Array((1 << 20) + 1));
  check((await closedWithin(phone, 3000)) === 1009, "oversize message closes with 1009");
  mac.close();
}

// Text frame.
{
  const { mac, phone } = await pair();
  phone.send("text from clients is rejected");
  check((await closedWithin(phone, 2000)) === 1003, "text frame closes with 1003");
  await wait(200);
  check(!mac.saw.some((m) => m.includes("rejected")), "text frame not forwarded");
  mac.close();
}

// Message rate.
{
  const { mac, phone } = await pair();
  for (let i = 0; i < 1000; i++) phone.send(new Uint8Array(1));
  check((await closedWithin(phone, 3000)) === 4008, "message flood closes with 4008");
  mac.close();
}

// Byte rate.
{
  const { mac, phone } = await pair();
  for (let i = 0; i < 40; i++) phone.send(new Uint8Array(1 << 20));
  check((await closedWithin(phone, 10000)) === 4009, "byte flood closes with 4009");
  mac.close();
}

// Bad requests.
for (const [path, want] of [
  [`/r/${"g".repeat(64)}?role=mac`, 400],
  [`/r/${"B".repeat(64)}?role=mac`, 400],
  [`/r/${"b".repeat(63)}?role=mac`, 400],
  [`/r/${"b".repeat(64)}?role=admin`, 400],
  [`/r/${"b".repeat(64)}`, 400],
  [`/r/${"b".repeat(64)}?role=mac`, 426],
  [`/nope`, 404],
]) {
  const res = await fetch(http + path);
  check(res.status === want, `${path.slice(0, 24)}... -> ${res.status} (want ${want})`);
}

// Connection rate, last.
{
  const statuses = [];
  for (let i = 0; i < 80; i++) statuses.push((await fetch(`${http}/r/${"b".repeat(64)}?role=mac`)).status);
  check(statuses.includes(429), `connection flood gets 429 (first at attempt ${statuses.indexOf(429) + 1})`);
}

console.log(failures ? `${failures} failed` : "all passed");
process.exit(failures ? 1 : 0);
