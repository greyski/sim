#!/bin/bash
# Builds build/SIM.app (release). Universal only with full Xcode installed.
# Signed with the first "Developer ID Application" identity in the keychain (hardened
# runtime, ready for notarization), or ad-hoc when there is none. SIGN_ID overrides.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="${1:-build/SIM.app}"   # optional output path
if swift build -c release --arch arm64 --arch x86_64 >/dev/null 2>&1; then
  BIN=.build/apple/Products/Release/SIM
else
  swift build -c release
  BIN=.build/release/SIM
fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SIM"

# App icon: the layered assets/AppIcon.icon (Icon Composer format) compiled by actool,
# which gives macOS 26 its glass treatment and older systems a rendered .icns.
# actool needs an absolute path to the .icon.
# Without Xcode, fall back to the flat icon-1024.png.
ICONDIR=$(mktemp -d)
if xcrun actool "$PWD/assets/AppIcon.icon" --compile "$ICONDIR" --platform macosx \
     --minimum-deployment-target 14.0 --app-icon AppIcon \
     --output-partial-info-plist "$ICONDIR/partial.plist" >/dev/null 2>&1 \
   && [ -f "$ICONDIR/Assets.car" ]; then
  cp "$ICONDIR/Assets.car" "$ICONDIR/AppIcon.icns" "$APP/Contents/Resources/"
else
  ICONSET=$ICONDIR/AppIcon.iconset
  mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s assets/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) assets/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
fi
# Mascot for in-app banners (trimmed to its bounds, 256 px).
cp assets/mascot/banner.png "$APP/Contents/Resources/Mascot.png"
# Buddy icons: Blobmoji (Apache 2.0); see assets/buddy-icons/LICENSE.
cp -R assets/buddy-icons "$APP/Contents/Resources/BuddyIcons"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>SIM</string>
  <key>CFBundleDisplayName</key><string>SIM</string>
  <key>CFBundleIdentifier</key><string>io.github.greyski.sim</string>
  <key>CFBundleExecutable</key><string>SIM</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.3.20</string>
  <key>CFBundleVersion</key><string>23</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>SIM shares your chats with your paired iPhone over your Wi-Fi.</string>
  <key>NSUserActivityTypes</key><array><string>INSendMessageIntent</string></array>
  <key>NSBonjourServices</key><array><string>_sim._tcp</string></array>
</dict></plist>
PLIST
# Everyday builds are signed ad hoc, which needs no keychain. Releases (RELEASE=1,
# set by package.sh) use a Developer ID identity if one is installed.
if [ "${RELEASE:-}" = 1 ]; then
  # Optional local setup (e.g. unlocking a signing keychain), kept outside the repo.
  SIGN_ENV="${SIGN_ENV:-$HOME/.config/sim-signing.env}"
  [ -f "$SIGN_ENV" ] && source "$SIGN_ENV"
  SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
fi
SIGN_ID="${SIGN_ID:-}"
if [ -n "$SIGN_ID" ] && [ "$SIGN_ID" != "-" ]; then
  # A Developer ID provisioning profile (MAC_PROFILE, kept outside the repo) lets
  # done alerts show the buddy's picture as communication notifications.
  if [ -n "${MAC_PROFILE:-}" ] && [ -f "$MAC_PROFILE" ]; then
    cp "$MAC_PROFILE" "$APP/Contents/embedded.provisionprofile"
    ENT=$(mktemp)
    TEAM=$(security cms -D -i "$MAC_PROFILE" | plutil -extract TeamIdentifier.0 raw -)
    cat > "$ENT" <<ENTS
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.application-identifier</key><string>$TEAM.io.github.greyski.sim</string>
  <key>com.apple.developer.team-identifier</key><string>$TEAM</string>
  <key>com.apple.developer.usernotifications.communication</key><true/>
</dict></plist>
ENTS
    codesign --force --options runtime --timestamp --entitlements "$ENT" --sign "$SIGN_ID" "$APP"
    rm -f "$ENT"
  else
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
  fi
else
  codesign --force --sign - "$APP"
fi
echo "Built $APP"
