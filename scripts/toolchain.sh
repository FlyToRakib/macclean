# Sourced by build-app.sh and test.sh. Works around Command Line Tools that ship without the
# Swift macro plugins the newest SDK needs. Does nothing with Xcode or a matching toolchain.
if [ -z "${SDKROOT:-}" ] && [[ "$(xcode-select -p)" == *CommandLineTools* ]]; then
  CLT="$(xcode-select -p)"
  # The macOS 27 SDK's SwiftUI needs a macro plugin the CLT doesn't ship: use an older SDK.
  if [ ! -e "$CLT/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ] \
     && [[ "$(xcrun --show-sdk-version)" != 2[0-6].* ]]; then
    OLDER="$(ls -d "$CLT"/SDKs/MacOSX2[0-6].*.sdk 2>/dev/null | sort -V | tail -1 || true)"
    if [ -n "$OLDER" ]; then
      echo "Building against $(basename "$OLDER") (no SwiftUI macro plugin in the Command Line Tools)"
      export SDKROOT="$OLDER"
    fi
  fi
  # swift-testing's macros aren't always found on their own: name the plugin explicitly.
  TESTING_PLUGIN="$CLT/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
  [ -e "$TESTING_PLUGIN" ] && TEST_FLAGS=(-Xswiftc -load-plugin-library -Xswiftc "$TESTING_PLUGIN")
fi
