#!/bin/bash
# Runs the test suite (works with just the Command Line Tools). Extra arguments go to swift test.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_FLAGS=()
source scripts/toolchain.sh
swift test ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"} "$@"
