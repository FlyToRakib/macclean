#!/bin/bash
# Builds build/MacClean.app with SwiftPM (no Xcode needed) and signs it.
#
#   scripts/build-app.sh                 ad-hoc signature (runs on this Mac)
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" scripts/build-app.sh
#   UNIVERSAL=1 scripts/build-app.sh     arm64 + x86_64
#
# Always signs with the Hardened Runtime (required for notarization).
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-1.0.0}"
BUILD="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
APP="build/MacClean.app"

source scripts/toolchain.sh

ARCHS=()
[ "${UNIVERSAL:-0}" = 1 ] && ARCHS=(--arch arm64 --arch x86_64)
# One build for every architecture: separate builds can share an output folder and overwrite
# each other.
swift build -c release ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)/MacClean"
if [ "${UNIVERSAL:-0}" = 1 ]; then
  [ "$(lipo -archs "$BIN")" = "x86_64 arm64" ] || [ "$(lipo -archs "$BIN")" = "arm64 x86_64" ] \
    || { echo "Expected a universal binary, got: $(lipo -archs "$BIN")"; exit 1; }
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MacClean"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# Translations from the String Catalog (Resources/Localizable.xcstrings), no Xcode needed.
python3 scripts/strings.py compile "$APP/Contents/Resources"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

TS=()
[ "$SIGN_IDENTITY" != "-" ] && TS=(--timestamp)
codesign --force --options runtime ${TS[@]+"${TS[@]}"} \
  --entitlements Resources/MacClean.entitlements \
  --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"
echo "Built $APP (signed with: $SIGN_IDENTITY)"
