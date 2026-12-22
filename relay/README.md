# SIM relay

Lets the phone app reach SIM on your Mac when they aren't on the same network.
It's a Cloudflare Worker with one Durable Object per paired Mac ("room").

- `GET /r/<room>?role=mac|phone` opens a WebSocket. A room holds one Mac and up
  to one phone; a new connection on either side replaces the old one.
- Binary messages from one side go to the other. The relay adds only
  `{"peer":"up"}` and `{"peer":"down"}` text messages, plus `{"push":"on"}` to
  the Mac when it can send pushes (see below).
- Messages are sealed end to end with keys derived from the pairing key. The
  room id is a hash of a separately derived secret, so the relay can't read or
  forge anything. It stores nothing and doesn't log payloads.

## Pushes

When a buddy finishes, the Mac can ask the relay to push a notification to the
phone, even when the phone app isn't running. The Mac sends one text message:
`{"notify":"<sealed note>","token":"<device token>","env":"production"}`
(`"sandbox"` for development builds). The note names the buddy and is sealed
with the pairing keys, so the relay and Apple only see "A buddy is done." and
ciphertext; the phone opens it to show the name. The relay keeps no tokens: the
Mac sends one with each request. If Apple says the token is dead, the relay
tells the Mac `{"push":"gone"}`.

Pushes need an Apple Push Notifications key (`.p8`) from the Apple Developer
account that signs the phone app. Without all four settings below the relay
runs as before and never sends `{"push":"on"}`, so the Mac doesn't ask.

```sh
npx wrangler secret put APNS_KEY < AuthKey_XXXXXXXXXX.p8
echo XXXXXXXXXX | npx wrangler secret put APNS_KEY_ID      # the key's id
echo YYYYYYYYYY | npx wrangler secret put APNS_TEAM        # your team id
echo io.github.greyski.sim.phone | npx wrangler secret put APNS_TOPIC   # the phone app's bundle id
```

`wrangler dev --local` can't reach Apple (it needs HTTP/2), so pushes only work deployed.
- It uses the WebSocket Hibernation API, so idle connections cost nothing.

## Limits

| Limit | Value | When exceeded |
| --- | --- | --- |
| Room id / role | 64 lowercase hex / `mac` or `phone` | HTTP 400 |
| Connection attempts per IP | 60 per minute (approximate, per location) | HTTP 429 |
| Message size | 1 MB (the apps split bigger frames) | close 1009 |
| Text messages from clients | only a Mac's push request, up to 2 KB | close 1003 |
| Pushes per Mac socket | one per 5 s, bursts up to 10 | dropped |
| Messages per socket | 50/s, bursts up to 500 | close 4008 |
| Bytes per socket | 20 MB/min, bursts up to 32 MB | close 4009 |
| Idle room | no client messages for 24 h | close 4002 |

Other close codes: 4000 (a newer Mac took over), 4001 (a newer phone took over).
The per-IP limit uses the `CONNECTS` rate-limit binding in `wrangler.toml`;
without it the relay still runs, just without that check.

## Run it locally

```sh
npm install
npx wrangler dev --local     # ws://127.0.0.1:8787
npm run smoke                # in another terminal
```

The smoke test ends by tripping the per-IP limit, so wait a minute between runs.

## Host your own

1. `npm install`, then `npx wrangler login`.
2. In `wrangler.toml`, point `routes` at a domain on your Cloudflare account,
   or delete it to use `sim-relay.<account>.workers.dev`. Give the
   `[[ratelimits]]` binding a `namespace_id` not used elsewhere in your account.
3. `npx wrangler deploy`.
4. In SIM on your Mac, open Pair Phone…, enter `wss://<your host>` under Relay,
   press Return, and scan the new code with your phone.

The free Workers plan is enough.
