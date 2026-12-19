#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
# App-hosted tests launch the host app via launchd. If build products live on
# a removable volume (the repo's own build/ dir), macOS shows a TCC "access
# files on a removable volume" prompt and the launched app hangs in dyld before
# main -> "test runner hung before establishing connection". Keep derived data
# on the boot volume.
DERIVED="${HEXPAD_TEST_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/Hexpad-AppTests}"
mkdir -p "$DERIVED"
if [ "$(stat -f %d "$DERIVED")" != "$(stat -f %d /)" ]; then
  echo "error: derived data '$DERIVED' is not on the boot volume; set HEXPAD_TEST_DERIVED_DATA" >&2
  exit 1
fi
xcodegen generate >/dev/null
exec xcodebuild -project Hexpad.xcodeproj -scheme Hexpad -configuration Debug -derivedDataPath "$DERIVED" test "$@"
