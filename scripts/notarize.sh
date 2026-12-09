#!/bin/bash
# Notarizes and staples a signed MacClean.app or .dmg.
#
#   scripts/notarize.sh                      build/MacClean.app
#   scripts/notarize.sh build/MacClean-1.0.0.dmg
#
# Needs a paid Apple Developer account, a file signed with a "Developer ID Application"
# certificate (see build-app.sh), and a notarytool keychain profile created once with:
#   xcrun notarytool store-credentials macclean --apple-id you@example.com --team-id TEAMID
set -euo pipefail
cd "$(dirname "$0")/.."
PROFILE="${NOTARY_PROFILE:-macclean}"
TARGET="${1:-build/MacClean.app}"

codesign -dv "$TARGET" 2>&1 | grep -q "Authority=Developer ID Application" \
  || { echo "Sign $TARGET with a Developer ID Application certificate first."; exit 1; }

case "$TARGET" in
  *.app)
    ZIP="build/notarize-upload.zip"
    ditto -c -k --keepParent "$TARGET" "$ZIP"
    xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
    rm -f "$ZIP"
    xcrun stapler staple "$TARGET"
    spctl --assess --type execute --verbose "$TARGET"
    ;;
  *.dmg)
    xcrun notarytool submit "$TARGET" --keychain-profile "$PROFILE" --wait
    xcrun stapler staple "$TARGET"
    spctl --assess --type open --context context:primary-signature --verbose "$TARGET"
    ;;
  *) echo "Expected a .app or .dmg: $TARGET"; exit 1 ;;
esac
echo "Notarized and stapled $TARGET"
