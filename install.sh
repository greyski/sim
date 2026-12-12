#!/bin/bash
# Installs or updates SIM from the latest GitHub release:
#   curl -fsSL https://raw.githubusercontent.com/greyski/sim/main/install.sh | bash
# Replaces SIM.app in /Applications (or ~/Applications); chats, groups and names are kept.
set -euo pipefail

URL="https://github.com/greyski/sim/releases/latest/download/SIM.zip"

die() { echo "SIM install: $*" >&2; exit 1; }

major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 14 ] || die "SIM needs macOS 14 (Sonoma) or later; this Mac has $(sw_vers -productVersion)."

if ! command -v claude >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/claude" ] \
   && [ ! -x /opt/homebrew/bin/claude ] && [ ! -x /usr/local/bin/claude ]; then
  echo
  echo "Heads up: Claude Code isn't installed (the 'claude' command wasn't found)."
  echo "SIM needs it. Install it from https://claude.com/claude-code, then open SIM;"
  echo "it will walk you through signing in."
  echo
fi

DEST=/Applications
[ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
echo "Downloading SIM..."
curl -fsSL "$URL" -o "$TMP/SIM.zip" || die "download failed ($URL)."
ditto -x -k "$TMP/SIM.zip" "$TMP" || die "couldn't unzip the download."
[ -d "$TMP/SIM.app" ] || die "the download didn't contain SIM.app."

if pgrep -xq SIM; then
  echo "Quitting the running SIM..."
  osascript -e 'tell application id "io.github.greyski.sim" to quit' >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -xq SIM || break; sleep 1; done
fi

rm -rf "$DEST/SIM.app"
mv "$TMP/SIM.app" "$DEST/SIM.app"
xattr -dr com.apple.quarantine "$DEST/SIM.app" 2>/dev/null || true
echo "Installed $DEST/SIM.app"
open "$DEST/SIM.app"
