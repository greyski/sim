#!/bin/bash
# Zips SIM.app into build/SIM.zip. No version in the name so install.sh can always
# fetch releases/latest/download/SIM.zip.
set -euo pipefail
cd "$(dirname "$0")/.."
# Built in a temp folder so a SIM running from build/SIM.app isn't replaced.
T=$(mktemp -d)
scripts/build-app.sh "$T/SIM.app"
V=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$T/SIM.app/Contents/Info.plist")
mkdir -p build
rm -f "build/SIM.zip"
ditto -c -k --keepParent "$T/SIM.app" "build/SIM.zip"
rm -rf "$T"
echo "Packaged build/SIM.zip (version $V); attach it to a GitHub release tagged v$V"
