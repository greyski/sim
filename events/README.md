# SIM events

A small Cloudflare Worker that receives SIM's anonymous diagnostic events and
stores them in a D1 database. Nothing can be read back over HTTP.

- `POST /e` takes a batch: an install id, the app, its version, the OS version,
  and up to 100 events, each a name, a time and a few short values.
- Limits: 30 posts a minute per address, 64 KB a post, 20,000 events a day in
  total, and rows are deleted after 90 days. The address is never stored.

## Deploy your own

```
npm install
npx wrangler d1 create sim-events        # put the id in wrangler.toml
npx wrangler d1 execute sim-events --remote --file schema.sql
npx wrangler deploy
node smoke.mjs https://your.host/e
```

Then point SIM at it:
`defaults write io.github.greyski.sim eventsURL https://your.host/e`

Read events with `scripts/events.sh` from the repo root.
