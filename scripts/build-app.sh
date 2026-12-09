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

# The Command Line Tools ship no SwiftUI macro plugin, which the macOS 27 SDK's SwiftUI needs
# (`@State` fails to expand). Without Xcode, build against an older SDK that still has one.
if [ -z "${SDKROOT:-}" ] && [[ "$(xcode-select -p)" == *CommandLineTools* ]]; then
  CLT_SDKS="$(xcode-select -p)/SDKs"
  if [ ! -e "$(xcode-select -p)/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ] \
     && [[ "$(xcrun --show-sdk-version)" != 2[0-6].* ]]; then
    OLDER="$(ls -d "$CLT_SDKS"/MacOSX2[0-6].*.sdk 2>/dev/null | sort -V | tail -1 || true)"
    if [ -n "$OLDER" ]; then
      echo "Building against $(basename "$OLDER") (no SwiftUI macro plugin in the Command Line Tools)"
      export SDKROOT="$OLDER"
    fi
  fi
fi

if [ "${UNIVERSAL:-0}" = 1 ]; then
  swift build -c release --arch arm64
  swift build -c release --arch x86_64
  BIN="build/MacClean-universal"
  mkdir -p build
  lipo -create -output "$BIN" .build/arm64-apple-macosx/release/MacClean .build/x86_64-apple-macosx/release/MacClean
else
  swift build -c release
  BIN="$(swift build -c release --show-bin-path)/MacClean"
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
