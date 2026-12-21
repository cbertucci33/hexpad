#!/bin/sh
# Hexpad full regression suite.
#
# Runs, in order:
#   1. SwiftLint        — zero violations across Sources and Tests
#   2. Kit unit tests   — `swift test`
#   3. App-hosted tests — Tools/run-app-tests.sh (HexpadAppTests)
#   4. UI tests         — XCUITest scheme HexpadUITests
#
# Usage:
#   Tools/run-regression.sh            # everything
#   Tools/run-regression.sh --no-ui    # skip UI tests (needs an unlocked console)
#   Tools/run-regression.sh --quick    # lint + Kit only (~15s)
#
# Individual stages can also be skipped with --no-lint, --no-kit, --no-app,
# --no-ui. Any failing stage aborts the run with a non-zero exit code.
#
# Derived data stays on the boot volume (removable-volume derived data makes
# the app-hosted test host hang behind a TCC prompt). Override with
# HEXPAD_TEST_DERIVED_DATA / HEXPAD_UI_DERIVED_DATA.
set -eu
cd "$(dirname "$0")/.."

RUN_LINT=1
RUN_KIT=1
RUN_APP=1
RUN_UI=1
for arg in "$@"; do
  case "$arg" in
    --no-lint) RUN_LINT=0 ;;
    --no-kit) RUN_KIT=0 ;;
    --no-app) RUN_APP=0 ;;
    --no-ui) RUN_UI=0 ;;
    --quick) RUN_APP=0; RUN_UI=0 ;;
    *) echo "run-regression: unknown option $arg" >&2; exit 2 ;;
  esac
done

DERIVED="${HEXPAD_TEST_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/Hexpad-AppTests}"
UI_DERIVED="${HEXPAD_UI_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/Hexpad-UITests}"
LOG_DIR="${HEXPAD_REGRESSION_LOGS:-/tmp}"
mkdir -p "$LOG_DIR"

fail() {
  echo "REGRESSION FAIL: $1"
  exit 1
}

run_stage() {
  name="$1"
  log="$LOG_DIR/regression-$name.log"
  shift
  echo "== $name"
  if "$@" > "$log" 2>&1; then
    echo "   PASS ($log)"
  else
    echo "   FAIL ($log)"
    tail -40 "$log"
    fail "$name"
  fi
}

if [ "$RUN_LINT" = 1 ]; then
  echo "== lint"
  lint_out=$(swiftlint lint --quiet --no-cache 2>&1) || true
  if [ -n "$lint_out" ]; then
    printf '%s\n' "$lint_out" | head -40
    echo "REGRESSION FAIL: lint (violations above)"
    exit 1
  fi
  echo "   PASS (SwiftLint: zero violations)"
fi

if [ "$RUN_KIT" = 1 ]; then
  echo "== kit"
  if swift test > "$LOG_DIR/regression-kit.log" 2>&1; then
    grep -E "Executed .* tests" "$LOG_DIR/regression-kit.log" | tail -1 | sed 's/^/   /'
    echo "   PASS ($LOG_DIR/regression-kit.log)"
  else
    tail -40 "$LOG_DIR/regression-kit.log"
    fail "kit"
  fi
fi

if [ "$RUN_APP" = 1 ]; then
  echo "== app"
  if HEXPAD_TEST_DERIVED_DATA="$DERIVED" Tools/run-app-tests.sh > "$LOG_DIR/regression-app.log" 2>&1; then
    grep -E "Executed .* tests" "$LOG_DIR/regression-app.log" | tail -1 | sed 's/^/   /'
    echo "   PASS ($LOG_DIR/regression-app.log)"
  else
    tail -40 "$LOG_DIR/regression-app.log"
    fail "app"
  fi
fi

if [ "$RUN_UI" = 1 ]; then
  locked=$(ioreg -n Root -d1 | grep -c '"CGSSessionScreenIsLocked"=Yes' || true)
  if [ "$locked" -gt 0 ]; then
    echo "== ui"
    echo "   console is locked; UI tests need an unlocked screen (re-run unlocked, or --no-ui)"
    fail "ui (locked console)"
  fi
  echo "== ui"
  Tools/prepare-real-file-fixtures.sh >/dev/null
  xcodegen generate >/dev/null
  # RealFileVerificationUITests launches the installed /Applications app by URL.
  # Run it separately: when it shares a run with the Debug-hosted tests, both
  # apps share a bundle id and XCUITest fails to launch the installed copy.
  if xcodebuild test -project Hexpad.xcodeproj -scheme HexpadUITests \
      -configuration Debug -derivedDataPath "$UI_DERIVED" \
      -skip-testing:HexpadUITests/RealFileVerificationUITests \
      > "$LOG_DIR/regression-ui.log" 2>&1 \
      && xcodebuild test -project Hexpad.xcodeproj -scheme HexpadUITests \
      -configuration Debug -derivedDataPath "$UI_DERIVED" \
      -only-testing:HexpadUITests/RealFileVerificationUITests \
      > "$LOG_DIR/regression-ui-installed.log" 2>&1; then
    grep -E "Executed .* tests" "$LOG_DIR/regression-ui.log" "$LOG_DIR/regression-ui-installed.log" \
      | sed 's/^/   /'
    echo "   PASS ($LOG_DIR/regression-ui.log, $LOG_DIR/regression-ui-installed.log)"
  else
    tail -40 "$LOG_DIR/regression-ui.log" 2>/dev/null
    tail -40 "$LOG_DIR/regression-ui-installed.log" 2>/dev/null
    fail "ui"
  fi
fi

# xcodebuild registers every build product with LaunchServices, so after the
# app/UI stages the Open With menu can list stale build copies (the 1.1.0
# regression). Clean them and require exactly the installed app.
if [ "$RUN_APP" = 1 ] || [ "$RUN_UI" = 1 ]; then
  echo "== open-with"
  if Tools/open-with-regression.sh --fix > "$LOG_DIR/regression-open-with.log" 2>&1; then
    grep -E "HEXPAD-ENTRIES=|PASS:" "$LOG_DIR/regression-open-with.log" | tail -2 | sed 's/^/   /'
    echo "   PASS ($LOG_DIR/regression-open-with.log)"
  else
    tail -40 "$LOG_DIR/regression-open-with.log"
    fail "open-with"
  fi
fi

echo "REGRESSION PASS"
