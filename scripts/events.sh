#!/bin/bash
# Reads diagnostic events from the events database (needs a signed-in wrangler):
#   scripts/events.sh                    latest 50 events
#   scripts/events.sh installs           each install: version, macOS, last seen
#   scripts/events.sh failures           failed updates, chats and connections, last 7 days
#   scripts/events.sh install <id>       latest 200 events from one install (a prefix is enough)
#   scripts/events.sh sql "<query>"      any query
set -euo pipefail
cd "$(dirname "$0")/../events"

case "${1:-latest}" in
  latest)   Q="SELECT at, substr(install,1,8) AS install, version, name, props FROM events ORDER BY id DESC LIMIT 50" ;;
  installs) Q="SELECT substr(install,1,8) AS install, app, max(version) AS version, max(os) AS os, count(*) AS events, max(at) AS last_seen FROM events GROUP BY install ORDER BY last_seen DESC" ;;
  failures) Q="SELECT at, substr(install,1,8) AS install, version, name, props FROM events WHERE (name LIKE '%fail%' OR name LIKE '%quit%' OR name = 'relay.stopped') AND name != 'app.quit' AND received > datetime('now','-7 days') ORDER BY id DESC LIMIT 200" ;;
  install)  [[ "${2:-}" =~ ^[0-9a-f-]+$ ]] || { echo "usage: $0 install <id>" >&2; exit 2; }
            Q="SELECT at, version, name, props FROM events WHERE install LIKE '$2%' ORDER BY id DESC LIMIT 200" ;;
  sql)      Q="${2:?usage: $0 sql \"<query>\"}" ;;
  *)        sed -n '2,7p' "$0" >&2; exit 2 ;;
esac

npx wrangler d1 execute sim-events --remote --json --command "$Q" 2>/dev/null | python3 -c '
import json, sys
rows = json.load(sys.stdin)[0]["results"]
if not rows: sys.exit("no rows")
cols = list(rows[0])
widths = [min(60, max(len(c), *(len(str(r[c])) for r in rows))) for c in cols[:-1]]
for r in [dict(zip(cols, cols))] + rows:
    print("  ".join(str(r[c])[:w].ljust(w) for c, w in zip(cols, widths)), " " + str(r[cols[-1]]))
'
