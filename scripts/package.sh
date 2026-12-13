#!/bin/bash
# Zips SIM.app into build/SIM.zip. No version in the name so install.sh can always
# fetch releases/latest/download/SIM.zip.
set -euo pipefail
cd "$(dirname "$0")/.."
# Built in a temp folder so a SIM running from build/SIM.app isn't replaced.
T=$(mktemp -d)
RELEASE=1 scripts/build-app.sh "$T/SIM.app"
V=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$T/SIM.app/Contents/Info.plist")
mkdir -p build
rm -f "build/SIM.zip"
ditto -c -k --keepParent "$T/SIM.app" "build/SIM.zip"
# Notarize when a notarytool keychain profile exists (NOTARY_PROFILE, default "SIM";
# create it with `xcrun notarytool store-credentials`). Stapling lets Gatekeeper
# accept the app offline; the zip is rebuilt so it carries the ticket.
PROFILE="${NOTARY_PROFILE:-SIM}"
SIGNER=$(codesign -dv --verbose=2 "$T/SIM.app" 2>&1 || true)
if [[ "$SIGNER" == *"Authority=Developer ID Application"* ]] \
   && xcrun notarytool history -p "$PROFILE" >/dev/null 2>&1; then
  echo "Notarizing..."
  xcrun notarytool submit "build/SIM.zip" -p "$PROFILE" --wait | tee "$T/notary.log"
  grep -q 'status: Accepted' "$T/notary.log" || { echo "Notarization failed"; exit 1; }
  xcrun stapler staple "$T/SIM.app"
  rm -f "build/SIM.zip"
  ditto -c -k --keepParent "$T/SIM.app" "build/SIM.zip"
else
  echo "Not notarized (no Developer ID signature or no notarytool profile \"$PROFILE\")"
fi
rm -rf "$T"
echo "Packaged build/SIM.zip (version $V); attach it to a GitHub release tagged v$V"
