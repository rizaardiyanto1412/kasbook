#!/bin/sh
# Builds a Release copy and installs it on a connected iPhone (cable, or Wi-Fi once paired).
# Free Apple ID signing expires after 7 days; run this again to renew.
#   DEVICE   device name or UDID (default: the first paired physical iPhone)
set -e
cd "$(dirname "$0")/.."
./scripts/generate.sh
# Physical iPhones only: the list also shows simulators.
DEVICE="${DEVICE:-$(xcrun devicectl list devices 2>/dev/null \
  | awk '/ physical/ && /iPhone/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9A-F]+-[0-9A-F]+/) { print $i; exit } }')}"
[ -n "$DEVICE" ] || { echo "No iPhone found. Connect it with a cable (or join the same Wi-Fi once paired)."; exit 1; }
# Optional: sign with an App Store Connect API key instead of an Apple ID in Xcode > Settings > Accounts.
#   ASC_KEY_DIR   folder with AuthKey_<id>.p8, key-id and issuer-id (default: ~/.apple-signing/account)
ASC_KEY_DIR="${ASC_KEY_DIR:-$HOME/.apple-signing/account}"
set --
if [ -f "$ASC_KEY_DIR/key-id" ] && [ -f "$ASC_KEY_DIR/issuer-id" ]; then
  KEY_ID=$(cat "$ASC_KEY_DIR/key-id")
  set -- -authenticationKeyPath "$ASC_KEY_DIR/AuthKey_$KEY_ID.p8" \
    -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$(cat "$ASC_KEY_DIR/issuer-id")"
fi
xcodebuild -project Moneybook.xcodeproj -scheme MoneybookiOS -configuration Release \
  -destination "generic/platform=iOS" -derivedDataPath build/device -allowProvisioningUpdates "$@" -quiet build
xcrun devicectl device install app --device "$DEVICE" build/device/Build/Products/Release-iphoneos/Moneybook.app
echo "Installed on $DEVICE"
