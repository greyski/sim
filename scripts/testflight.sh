#!/bin/bash
# Archives the iPhone app with the next build number and uploads it to TestFlight.
# Needs an App Store Connect API key, described by an env file outside the repo
# (ASC_ENV, default ~/claude/projects/sim-signing/keys/asc.env) with
# ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH and TEAM_ID.
set -euo pipefail
cd "$(dirname "$0")/../ios"
set -a; . "${ASC_ENV:-$HOME/claude/projects/sim-signing/keys/asc.env}"; set +a
KEY=$(eval echo "$ASC_KEY_PATH")

# Next build number: one past the number in project.yml, written back so it's committed.
BUILD=$(( $(sed -n 's/.*CURRENT_PROJECT_VERSION: "\([0-9]*\)".*/\1/p' project.yml) + 1 ))
sed -i '' "s/CURRENT_PROJECT_VERSION: \"[0-9]*\"/CURRENT_PROJECT_VERSION: \"$BUILD\"/" project.yml
xcodegen generate >/dev/null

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
xcodebuild -quiet -project SIMPhone.xcodeproj -scheme SIMPhone -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$T/SIM.xcarchive" archive \
  CODE_SIGNING_ALLOWED=NO DEVELOPMENT_TEAM="$TEAM_ID"
xcodebuild -exportArchive -archivePath "$T/SIM.xcarchive" -exportOptionsPlist "$T/ExportOptions.plist" \
  -exportPath "$T/export" "${AUTH[@]}" 2>&1 | grep -E "Upload succeeded|error|EXPORT"
rm -rf "$T"
echo "Uploaded iPhone build $BUILD; commit ios/project.yml"
