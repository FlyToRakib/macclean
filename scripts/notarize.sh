#!/bin/bash
# Notarizes and staples build/MacClean.app. Needs a paid Apple Developer account, an app signed
# with a "Developer ID Application" certificate (see build-app.sh), and a notarytool keychain
# profile created once with:
#   xcrun notarytool store-credentials macclean --apple-id you@example.com --team-id TEAMID
set -euo pipefail
cd "$(dirname "$0")/.."
PROFILE="${NOTARY_PROFILE:-macclean}"
APP="build/MacClean.app"
ZIP="build/MacClean.zip"

codesign -dv "$APP" 2>&1 | grep -q "Authority=Developer ID Application" \
  || { echo "Sign with a Developer ID Application certificate first (SIGN_IDENTITY=... scripts/build-app.sh)."; exit 1; }

ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose "$APP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "build/MacClean-$(defaults read "$PWD/$APP/Contents/Info" CFBundleShortVersionString).zip"
echo "Notarized and stapled. Ship the zip in build/."
