# SIM relay

Lets the phone app reach SIM on your Mac when they aren't on the same network.
It's a Cloudflare Worker with one Durable Object per paired Mac ("room").

- `GET /r/<room>?role=mac|phone` opens a WebSocket. A room holds one Mac and up
  to one phone; a new connection on either side replaces the old one.
- Binary messages from one side go to the other. The relay adds only
  `{"peer":"up"}` and `{"peer":"down"}` text messages.
- Messages are sealed end to end with keys derived from the pairing key. The
  room id is a hash of a separately derived secret, so the relay can't read or
  forge anything. It stores nothing and doesn't log payloads.
- Messages over 1 MB close the socket; the apps split bigger frames.
- It uses the WebSocket Hibernation API, so idle connections cost nothing.

## Run it locally

```sh
npm install
npx wrangler dev --local     # ws://127.0.0.1:8787
npm run smoke                # in another terminal
```

## Host your own

1. `npm install`, then `npx wrangler login`.
2. In `wrangler.toml`, point `routes` at a domain on your Cloudflare account,
   or delete it to use `sim-relay.<account>.workers.dev`.
3. `npx wrangler deploy`.
4. In SIM on your Mac, open Pair Phone…, enter `wss://<your host>` under Relay,
   press Return, and scan the new code with your phone.

The free Workers plan is enough.
