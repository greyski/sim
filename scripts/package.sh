#!/bin/bash
# Builds SIM and zips it for sharing: build/SIM.zip. The name has no
# version so install.sh can always fetch releases/latest/download/SIM.zip.
# The zip holds SIM.app, ad-hoc signed (no Developer ID yet), so a copy
# that arrives through a browser or AirDrop is quarantined; INSTALL.md
# covers installing it without that.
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
