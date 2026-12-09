#!/bin/bash
# Makes a release: tests, a universal app, and a DMG ready to upload to GitHub Releases.
#
#   VERSION=1.0.0 scripts/release.sh
#       Ad-hoc signed. Good for checking the steps; macOS will warn people who download it.
#
#   VERSION=1.0.0 SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" scripts/release.sh
#       Signed and notarized: the app is notarized and stapled, then the DMG is signed,
#       notarized and stapled too. Needs the notarytool profile (see notarize.sh).
#
# Leaves build/MacClean-<version>.dmg and build/MacClean-<version>.dmg.sha256.
# It never uploads anything: publish the DMG on GitHub yourself (see README, "Releasing").
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:?Set VERSION, for example VERSION=1.0.0}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
export VERSION SIGN_IDENTITY
APP="build/MacClean.app"
DMG="build/MacClean-$VERSION.dmg"
NOTARIZE=1
[ "$SIGN_IDENTITY" = "-" ] && NOTARIZE=0

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
  echo "VERSION should look like 1.0 or 1.0.0, not '$VERSION'."; exit 1
fi
if [ -n "$(git status --porcelain)" ]; then
  echo "The working tree has uncommitted changes. Commit them first so the release matches a commit."
  [ "${ALLOW_DIRTY:-0}" = 1 ] || exit 1
fi

echo "== 1/5 Tests"
scripts/test.sh

echo "== 2/5 Universal app (arm64 + x86_64)"
UNIVERSAL=1 scripts/build-app.sh
ARCHS="$(lipo -archs "$APP/Contents/MacOS/MacClean")"
echo "Architectures: $ARCHS"
[[ "$ARCHS" == *arm64* && "$ARCHS" == *x86_64* ]] || { echo "Not universal."; exit 1; }

echo "== 3/5 Notarize the app"
if [ "$NOTARIZE" = 1 ]; then
  scripts/notarize.sh "$APP"
else
  echo "Skipped: ad-hoc signed (set SIGN_IDENTITY to a Developer ID to notarize)."
fi

echo "== 4/5 DMG"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/MacClean.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname "MacClean $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
if [ "$NOTARIZE" = 1 ]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
fi

echo "== 5/5 Notarize the DMG and write its checksum"
if [ "$NOTARIZE" = 1 ]; then
  scripts/notarize.sh "$DMG"
else
  echo "Skipped: ad-hoc signed."
fi
hdiutil verify -quiet "$DMG"
(cd build && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")

echo
echo "Ready: $DMG ($(du -h "$DMG" | cut -f1))"
cat "$DMG.sha256"
[ "$NOTARIZE" = 1 ] || echo "Not notarized: people who download it must right-click MacClean and choose Open the first time."
