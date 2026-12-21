#!/bin/sh
# Stages the real-file UI fixtures on the boot volume for the real-file suites.
# Tests read/write /tmp/hexpad-manual-tests/work; keep it internal to avoid the
# removable-volume TCC prompt when Hexpad opens the fixture files.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/Tests/HexpadUITests/Fixtures/baseline"
DST="${HEXPAD_REAL_FIXTURES_DIR:-/tmp/hexpad-manual-tests}"
rm -rf "$DST"
mkdir -p "$DST/baseline" "$DST/work"
cp "$SRC"/* "$DST/baseline/"
cp "$SRC"/* "$DST/work/"
echo "real-file fixtures staged at $DST"
