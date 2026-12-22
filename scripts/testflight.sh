#!/bin/bash
# Archives the iPhone app and uploads it to TestFlight.
# Needs an App Store Connect API key, described by an env file outside the repo
# (ASC_ENV, default ~/claude/projects/sim-signing/keys/asc.env) with
# ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH and TEAM_ID.
set -euo pipefail
cd "$(dirname "$0")/../ios"
set -a; . "${ASC_ENV:-$HOME/claude/projects/sim-signing/keys/asc.env}"; set +a
KEY=$(eval echo "$ASC_KEY_PATH")

# Same version and build number as the Mac release in scripts/build-app.sh, so one
# number names both. BUILD overrides the build number to retry an upload.
plist() { sed -n "s#.*<key>$1</key><string>\(.*\)</string>.*#\1#p" ../scripts/build-app.sh; }
VERSION=$(plist CFBundleShortVersionString)
BUILD=${BUILD:-$(plist CFBundleVersion)}

T=$(mktemp -d)
cat > "$T/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>teamID</key><string>$TEAM_ID</string>
<key>signingStyle</key><string>automatic</string>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
EOF
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY"
      -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
# Signed at archive time so the push and keychain-sharing entitlements are kept.
xcodebuild -quiet -project SIMPhone.xcodeproj -scheme SIMPhone -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$T/SIM.xcarchive" archive \
  DEVELOPMENT_TEAM="$TEAM_ID" "${AUTH[@]}" \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD"
xcodebuild -exportArchive -archivePath "$T/SIM.xcarchive" -exportOptionsPlist "$T/ExportOptions.plist" \
  -exportPath "$T/export" "${AUTH[@]}" 2>&1 | grep -E "Upload succeeded|error|EXPORT"
rm -rf "$T"
echo "Uploaded iPhone $VERSION ($BUILD) to TestFlight"
