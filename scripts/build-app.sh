#!/bin/bash
# Builds build/SIM.app (release, ad-hoc signed). Needs the Xcode Command
# Line Tools (swift, sips, iconutil, codesign); with full Xcode installed the
# binary is universal (Apple silicon + Intel), otherwise it's for this Mac only.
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

# Icon: icon-1024.png -> AppIcon.icns
ICONSET=$(mktemp -d)/AppIcon.iconset
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s assets/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) assets/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
# Mascot for in-app banners (critter trimmed to its bounds, 256 px;
# made from critter-clear.png when the mascot changes).
cp assets/mascot/banner.png "$APP/Contents/Resources/Mascot.png"
# Toolbar icons: the critter doing each action (assets/icons/make_icons.py).
for i in im group setup attach send stop signon connect; do cp "assets/icons/$i.png" "$APP/Contents/Resources/Icon-$i.png"; done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>SIM</string>
  <key>CFBundleDisplayName</key><string>SIM</string>
  <key>CFBundleIdentifier</key><string>io.github.greyski.sim</string>
  <key>CFBundleExecutable</key><string>SIM</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Built $APP"
