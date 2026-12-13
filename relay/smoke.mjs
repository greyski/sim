// Pokes a running relay: forwarding, peer notes, the size cap and bad roles.
// Usage: node smoke.mjs [ws://127.0.0.1:8787]
const base = process.argv[2] ?? "ws://127.0.0.1:8787";
const room = "b".repeat(64);
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const open = (role, sink) => {
  const ws = new WebSocket(`${base}/r/${room}?role=${role}`);
  ws.binaryType = "arraybuffer";
  ws.onmessage = (e) => sink.push(typeof e.data === "string" ? e.data : `binary ${e.data.byteLength}`);
  return new Promise((r) => (ws.onopen = () => r(ws)));
};

const macSaw = [];
const phoneSaw = [];
const mac = await open("mac", macSaw);
const phone = await open("phone", phoneSaw);
await wait(300);
phone.send(new Uint8Array(1000));
phone.send("text from clients is ignored");
mac.send(new Uint8Array(10));
await wait(300);
const closed = new Promise((r) => (phone.onclose = (e) => r(e.code)));
phone.send(new Uint8Array(1_500_000));
console.log("oversized message closed the phone with code", await closed);
await wait(300);
console.log("mac saw:", macSaw);
console.log("phone saw:", phoneSaw);
const bad = new WebSocket(`${base}/r/${room}?role=admin`);
await new Promise((r) => {
  bad.onerror = () => r(console.log("bad role rejected"));
  bad.onopen = () => r(console.log("bad role ACCEPTED"));
});
mac.close();
