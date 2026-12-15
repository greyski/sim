#!/bin/bash
# Publishes the version in scripts/build-app.sh: packages and notarizes the Mac app,
# tags, creates the GitHub release with SIM.zip, checks the download, and uploads the
# iPhone app to TestFlight when anything it's built from changed since the last release.
# Usage: scripts/release.sh NOTES.md   (commit and push the version bump first)
set -euo pipefail
cd "$(dirname "$0")/.."
NOTES=${1:?usage: scripts/release.sh NOTES.md}
V=$(sed -n 's#.*<key>CFBundleShortVersionString</key><string>\(.*\)</string>.*#\1#p' scripts/build-app.sh)
TAG="v$V"

[ -z "$(git status --porcelain)" ] || { echo "Commit your changes first"; exit 1; }
git fetch -q origin
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "Push main first"; exit 1; }
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && { echo "$TAG already exists"; exit 1; }
PREV=$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)

scripts/package.sh
git tag "$TAG"
git push -q origin "$TAG"
gh release create "$TAG" build/SIM.zip --title "SIM $V" --notes-file "$NOTES"

# The published download must be this version and pass Gatekeeper.
D=$(mktemp -d)
curl -fsSL -o "$D/SIM.zip" "https://github.com/greyski/sim/releases/download/$TAG/SIM.zip"
ditto -x -k "$D/SIM.zip" "$D"
GOT=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$D/SIM.app/Contents/Info.plist")
[ "$GOT" = "$V" ] || { echo "Download is $GOT, expected $V"; exit 1; }
spctl -a -vv "$D/SIM.app"
rm -rf "$D"

if [ -z "$PREV" ] || ! git diff --quiet "$PREV" HEAD -- ios Sources/SIMCore Package.swift Package.resolved assets; then
  scripts/testflight.sh
else
  echo "iPhone app unchanged since $PREV; no TestFlight upload"
fi
