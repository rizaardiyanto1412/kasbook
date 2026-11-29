#!/bin/bash
# Builds a release binary and assembles a signed mac/build/Moneybook.app (Developer ID if available, else ad-hoc).
# Needs only the Command Line Tools (swift, sips, iconutil, codesign).
set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/Moneybook.app
VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"

echo "==> swift build (release)"
swift build -c release --product Moneybook
BIN_DIR=$(swift build -c release --show-bin-path)

echo "==> assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Moneybook" "$APP/Contents/MacOS/Moneybook"

echo "==> icon"
ICON_WORK=build/icon
rm -rf "$ICON_WORK" && mkdir -p "$ICON_WORK/AppIcon.iconset"
swift scripts/make-icon.swift "$ICON_WORK/icon-1024.png" > /dev/null
for s in 16 32 128 256 512; do
  sips -z $s $s "$ICON_WORK/icon-1024.png" --out "$ICON_WORK/AppIcon.iconset/icon_${s}x${s}.png" > /dev/null
  d=$((s * 2))
  sips -z $d $d "$ICON_WORK/icon-1024.png" --out "$ICON_WORK/AppIcon.iconset/icon_${s}x${s}@2x.png" > /dev/null
done
iconutil -c icns "$ICON_WORK/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>Moneybook</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>app.moneybook.mac</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>Moneybook</string>
  <key>CFBundleDisplayName</key><string>Moneybook</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.finance</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
  <key>NSAppTransportSecurity</key>
  <dict>
    <!-- Self-hosted servers on the LAN or localhost often use plain http. -->
    <key>NSAllowsArbitraryLoads</key><true/>
  </dict>
</dict>
</plist>
PLIST
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Sign with a Developer ID when the keychain has one (a stable identity, so macOS remembers keychain
# access across builds); otherwise ad-hoc. Override with SIGN_IDENTITY="-" or a full identity name.
SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ { print $2; exit }')}"
if [ -n "$SIGN_IDENTITY" ] && [ "$SIGN_IDENTITY" != "-" ]; then
  echo "==> codesign ($SIGN_IDENTITY, hardened runtime)"
  codesign --force --options runtime --timestamp -s "$SIGN_IDENTITY" "$APP"
else
  echo "==> codesign (ad-hoc)"
  codesign --force --deep -s - "$APP"
fi
codesign --verify --strict --verbose=1 "$APP"
echo "Built $(pwd)/$APP"
