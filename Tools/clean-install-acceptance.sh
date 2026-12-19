#!/usr/bin/env bash
# Hexpad clean-install and DMG acceptance harness.
#
# Verifies the DMG, mounts it read-only, checks the inner app bundle, gates on
# a clean machine state, installs to /Applications, launches with a fixture
# file, checks the session recents and Finder Open With registration, then
# removes the app and all app state it created.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REGRESSION="$SCRIPT_DIR/open-with-regression.sh"
PROBE_SRC="$SCRIPT_DIR/window-probe.swift"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"
PLISTBUDDY="/usr/libexec/PlistBuddy"

DMG="/Users/cb/Desktop/Hexpad-1.0.2.dmg"
EXPECT_SHA256=""
EYEBALL=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dmg)
            [[ $# -lt 2 ]] && { echo "error: --dmg requires a path" >&2; exit 2; }
            DMG="$2"; shift 2 ;;
        --dmg=*)
            DMG="${1#--dmg=}"; shift ;;
        --expect-sha256)
            [[ $# -lt 2 ]] && { echo "error: --expect-sha256 requires a hex value" >&2; exit 2; }
            EXPECT_SHA256="$2"; shift 2 ;;
        --expect-sha256=*)
            EXPECT_SHA256="${1#--expect-sha256=}"; shift ;;
        --eyeball)
            EYEBALL=1; shift ;;
        *)
            echo "error: unknown argument: $1" >&2
            echo "usage: $0 [--dmg <path>] [--expect-sha256 <hex>] [--eyeball]" >&2
            exit 2 ;;
    esac
done

OVERALL_FAIL=0
PREFLIGHT_FAIL=0
INSTALL_STARTED=0
CLEANUP_DONE=0
MOUNTED=0
MNT=""
WORK=""
TMPFIX=""
FIXTURE=""
PID=""

DMG_SIZE="not-run"
DMG_SHA256="not-run"
SPCTL_VERDICT="not-run"
STAPLER_VERDICT="not-run"
HEXPAD_PRE="not-run"
HEXPAD_POST_INSTALL="not-run"
HEXPAD_POST_CLEANUP="not-run"
ONSCREEN_WINDOWS="not-run"
MAIN_WINDOWS="not-run"
TITLE_MATCH="not-run"
RECENTS_OK="not-run"
MANUAL_GATE="skipped"
CLEANUP_APP_REMOVED="not-run"
CLEANUP_NO_PROCESS="not-run"
CLEANUP_ENTRIES_OK="not-run"

pass() { echo "PASS: $*"; }
fail() {
    echo "FAIL: $*"
    OVERALL_FAIL=1
    PREFLIGHT_FAIL=1
}

APP="/Applications/Hexpad.app"
APP_SUPPORT="$HOME/Library/Application Support/Hexpad"
APP_PLIST="$HOME/Library/Preferences/com.hexpad.Hexpad.plist"
APP_SAVED="$HOME/Library/Saved Application State/com.hexpad.Hexpad.savedState"
APP_CACHE="$HOME/Library/Caches/com.hexpad.Hexpad"
APP_HTTP="$HOME/Library/HTTPStorages/com.hexpad.Hexpad"
APP_EXEC="/Applications/Hexpad.app/Contents/MacOS/Hexpad"

find_hexpad_pids() {
    pgrep -f "$APP_EXEC" 2>/dev/null || true
}

run_regression() {
    # Sets REG_OUT and REG_RC and REG_ENTRIES (last HEXPAD-ENTRIES value, or "").
    REG_OUT="$("$REGRESSION" 2>&1)"
    REG_RC=$?
    REG_ENTRIES="$(printf '%s\n' "$REG_OUT" | sed -n 's/.*HEXPAD-ENTRIES=\([0-9][0-9]*\).*/\1/p' | tail -n 1)"
}

cleanup_and_verify() {
    [[ "$CLEANUP_DONE" -eq 1 ]] && return 0
    CLEANUP_DONE=1

    echo
    echo "=== j) Cleanup ==="
    local pids i
    osascript -e 'tell application "Hexpad" to quit' >/dev/null 2>&1 || true
    for i in 1 2 3 4 5; do
        if [[ -z "$(find_hexpad_pids)" ]]; then
            break
        fi
        sleep 1
    done
    pids="$(find_hexpad_pids)"
    if [[ -n "$pids" ]]; then
        echo "cleanup: app still running, sending SIGTERM to: $pids"
        # shellcheck disable=SC2086
        kill $pids 2>/dev/null || true
        sleep 1
        pids="$(find_hexpad_pids)"
        if [[ -n "$pids" ]]; then
            echo "cleanup: app still running, sending SIGKILL to: $pids"
            # shellcheck disable=SC2086
            kill -9 $pids 2>/dev/null || true
            sleep 1
        fi
    fi

    rm -rf "$APP"
    if [[ -n "$TMPFIX" ]]; then
        rm -rf "$TMPFIX"
    fi
    rm -rf "$APP_SUPPORT"
    rm -f "$APP_PLIST"
    rm -rf "$APP_SAVED"
    rm -rf "$APP_CACHE"
    rm -rf "$APP_HTTP"
    "$LSREGISTER" -u "$APP" >/dev/null 2>&1 || true

    if [[ ! -e "$APP" ]]; then
        CLEANUP_APP_REMOVED="yes"
        pass "cleanup: /Applications/Hexpad.app removed"
    else
        CLEANUP_APP_REMOVED="no"
        fail "cleanup: /Applications/Hexpad.app still exists"
    fi

    pids="$(find_hexpad_pids)"
    if [[ -z "$pids" ]]; then
        CLEANUP_NO_PROCESS="yes"
        pass "cleanup: no Hexpad process running"
    else
        CLEANUP_NO_PROCESS="no"
        fail "cleanup: Hexpad process still running (pid: $pids)"
    fi

    # LaunchServices can update asynchronously after unregistering.
    # open-with-regression.sh exits 1 when the count is not exactly 1, so only
    # its HEXPAD-ENTRIES line is authoritative for the 0-entry checks here.
    for i in 1 2 3 4 5; do
        run_regression
        if [[ "${REG_ENTRIES:-x}" == "0" ]]; then
            break
        fi
        sleep 1
    done
    HEXPAD_POST_CLEANUP="${REG_ENTRIES:-unknown}"
    if [[ "${REG_ENTRIES:-x}" == "0" ]]; then
        CLEANUP_ENTRIES_OK="yes"
        pass "cleanup: HEXPAD-ENTRIES=$HEXPAD_POST_CLEANUP"
    else
        CLEANUP_ENTRIES_OK="no"
        fail "cleanup: HEXPAD-ENTRIES=${REG_ENTRIES:-missing}, expected 0"
        printf '%s\n' "$REG_OUT" | sed 's/^/  /'
    fi
}

on_exit() {
    if [[ "$INSTALL_STARTED" -eq 1 && "$CLEANUP_DONE" -eq 0 ]]; then
        cleanup_and_verify
    fi
    if [[ "$MOUNTED" -eq 1 && -n "$MNT" ]]; then
        hdiutil detach "$MNT" >/dev/null 2>&1 || hdiutil detach -force "$MNT" >/dev/null 2>&1 || true
        MOUNTED=0
    fi
    [[ -n "$MNT" ]] && rm -rf "$MNT"
    [[ -n "$WORK" ]] && rm -rf "$WORK"
}
trap on_exit EXIT

print_summary() {
    echo
    echo "=== k) Final summary ==="
    printf '%-28s %s\n' "Metric" "Value"
    printf '%-28s %s\n' "sha256" "$DMG_SHA256"
    printf '%-28s %s\n' "dmg-size-bytes" "$DMG_SIZE"
    printf '%-28s %s\n' "ONSCREEN-WINDOWS" "$ONSCREEN_WINDOWS"
    printf '%-28s %s\n' "MAIN-WINDOWS" "$MAIN_WINDOWS"
    printf '%-28s %s\n' "TITLE-MATCH" "$TITLE_MATCH"
    printf '%-28s %s\n' "RECENTS-OK" "$RECENTS_OK"
    printf '%-28s %s\n' "HEXPAD-ENTRIES(pre)" "$HEXPAD_PRE"
    printf '%-28s %s\n' "HEXPAD-ENTRIES(post-install)" "$HEXPAD_POST_INSTALL"
    printf '%-28s %s\n' "HEXPAD-ENTRIES(post-cleanup)" "$HEXPAD_POST_CLEANUP"
    printf '%-28s %s\n' "spctl-verdict" "$SPCTL_VERDICT"
    printf '%-28s %s\n' "stapler-verdict" "$STAPLER_VERDICT"
    printf '%-28s %s\n' "manual-gate" "$MANUAL_GATE"
    printf '%-28s %s\n' "cleanup-app-removed" "$CLEANUP_APP_REMOVED"
    printf '%-28s %s\n' "cleanup-no-process" "$CLEANUP_NO_PROCESS"
    printf '%-28s %s\n' "cleanup-entries-ok" "$CLEANUP_ENTRIES_OK"
    if [[ "$OVERALL_FAIL" -eq 0 ]]; then
        echo "OVERALL: PASS"
    else
        echo "OVERALL: FAIL"
    fi
}

abort_preflight() {
    echo
    echo "ABORT: $*"
    echo "No changes were made to /Applications or Hexpad app state."
    print_summary
    exit 1
}

# --- a) DMG checks ---
echo "=== a) DMG ==="
if [[ ! -f "$DMG" ]]; then
    fail "DMG not found: $DMG"
    abort_preflight "DMG missing"
fi
DMG_SIZE="$(stat -f%z "$DMG" 2>/dev/null || stat -c%s "$DMG" 2>/dev/null || echo unknown)"
DMG_SHA256="$(shasum -a 256 "$DMG" | awk '{print $1}')"
pass "DMG exists: $DMG (size=$DMG_SIZE, sha256=$DMG_SHA256)"
if [[ -n "$EXPECT_SHA256" ]]; then
    if [[ "$DMG_SHA256" == "$EXPECT_SHA256" ]]; then
        pass "sha256 matches expected: $EXPECT_SHA256"
    else
        fail "sha256 mismatch: measured=$DMG_SHA256 expected=$EXPECT_SHA256"
    fi
fi
if [[ "$PREFLIGHT_FAIL" -ne 0 ]]; then
    abort_preflight "DMG check failed"
fi

# --- b) Mount DMG ---
echo
echo "=== b) Mount DMG ==="
MNT="$(mktemp -d "${TMPDIR:-/tmp}/hexpad-accept-mnt.XXXXXX")" || abort_preflight "mktemp mount dir failed"
echo "mountpoint: $MNT"
if hdiutil attach -readonly -nobrowse -mountpoint "$MNT" "$DMG"; then
    MOUNTED=1
    pass "DMG attached read-only at $MNT"
else
    fail "hdiutil attach failed for $DMG"
    abort_preflight "DMG mount failed"
fi

# --- c) Inner app checks ---
echo
echo "=== c) Inner app bundle checks ==="
APP_IN_DMG="$MNT/Hexpad.app"
if [[ ! -d "$APP_IN_DMG" ]]; then
    fail "inner app bundle missing: $APP_IN_DMG"
    abort_preflight "inner app bundle missing"
fi

BUNDLE_ID="$("$PLISTBUDDY" -c 'Print :CFBundleIdentifier' "$APP_IN_DMG/Contents/Info.plist" 2>/dev/null || true)"
if [[ "$BUNDLE_ID" == "com.hexpad.Hexpad" ]]; then
    pass "CFBundleIdentifier=$BUNDLE_ID"
else
    fail "CFBundleIdentifier=$BUNDLE_ID (expected com.hexpad.Hexpad)"
fi

BUNDLE_VERSION="$("$PLISTBUDDY" -c 'Print :CFBundleShortVersionString' "$APP_IN_DMG/Contents/Info.plist" 2>/dev/null || true)"
if [[ "$BUNDLE_VERSION" == "1.0.2" ]]; then
    pass "CFBundleShortVersionString=$BUNDLE_VERSION"
else
    fail "CFBundleShortVersionString=$BUNDLE_VERSION (expected 1.0.2)"
fi

CODESIGN_VERIFY_OUT="$(codesign --verify --deep --strict "$APP_IN_DMG" 2>&1)"
CODESIGN_VERIFY_RC=$?
if [[ "$CODESIGN_VERIFY_RC" -eq 0 ]]; then
    pass "codesign --verify --deep --strict exit=0"
else
    fail "codesign --verify --deep --strict exit=$CODESIGN_VERIFY_RC output=${CODESIGN_VERIFY_OUT:-<empty>}"
fi

CODESIGN_DV_OUT="$(codesign -dv --verbose=4 "$APP_IN_DMG" 2>&1 || true)"
TEAM_LINE="$(printf '%s\n' "$CODESIGN_DV_OUT" | grep -E '^TeamIdentifier=' | head -n 1)"
if [[ "$TEAM_LINE" == *"7DPYQ5JYVF"* ]]; then
    pass "codesign team id: $TEAM_LINE"
else
    fail "codesign team id: measured '${TEAM_LINE:-missing}' (expected TeamIdentifier=7DPYQ5JYVF)"
fi

SPCTL_OUT="$(spctl --assess --type execute --verbose=2 "$APP_IN_DMG" 2>&1)"
SPCTL_RC=$?
if [[ "$SPCTL_RC" -eq 0 && "$SPCTL_OUT" == *accepted* ]]; then
    SPCTL_VERDICT="accepted"
    pass "spctl assess: accepted (exit $SPCTL_RC)"
else
    SPCTL_VERDICT="rejected (exit $SPCTL_RC): $(printf '%s' "$SPCTL_OUT" | tr '\n' ' ')"
    fail "spctl assess: $SPCTL_VERDICT"
fi

STAPLER_OUT="$(xcrun stapler validate "$APP_IN_DMG" 2>&1)"
STAPLER_RC=$?
if [[ "$STAPLER_RC" -eq 0 ]]; then
    STAPLER_VERDICT="valid"
    pass "stapler validate: valid (exit $STAPLER_RC)"
else
    STAPLER_VERDICT="invalid (exit $STAPLER_RC): $(printf '%s' "$STAPLER_OUT" | tr '\n' ' ')"
    fail "stapler validate: $STAPLER_VERDICT"
fi

# --- d) Pre-existing state gate ---
echo
echo "=== d) Pre-existing state gate ==="
if [[ ! -e "$APP" ]]; then
    pass "no pre-existing $APP"
else
    fail "pre-existing $APP found; remove it first (e.g. rm -rf \"$APP\") and re-run — harness will not touch it"
fi

# The mounted DMG's copy is offered by LaunchServices while attached; detach
# for the registration probe so only pre-existing registrations are counted.
if [[ "$MOUNTED" -eq 1 && -n "$MNT" ]]; then
    if hdiutil detach "$MNT" >/dev/null 2>&1; then
        MOUNTED=0
    else
        fail "failed to detach DMG before pre-install registration check"
    fi
fi
run_regression
HEXPAD_PRE="${REG_ENTRIES:-unknown}"
echo "open-with-regression output:"
printf '%s\n' "$REG_OUT" | sed 's/^/  /'
if [[ "${REG_ENTRIES:-x}" == "0" ]]; then
    pass "pre-install HEXPAD-ENTRIES=$HEXPAD_PRE"
else
    fail "pre-install state not clean: HEXPAD-ENTRIES=$HEXPAD_PRE, expected 0"
fi

if [[ "$PREFLIGHT_FAIL" -ne 0 ]]; then
    abort_preflight "pre-existing state gate failed; harness made no changes"
fi

# --- e) Install ---
echo
echo "=== e) Install ==="
if hdiutil attach -readonly -nobrowse -mountpoint "$MNT" "$DMG" >/dev/null; then
    MOUNTED=1
    pass "DMG re-attached read-only for install"
else
    fail "hdiutil re-attach failed for $DMG"
    abort_preflight "DMG re-mount failed"
fi
INSTALL_STARTED=1
if ditto "$APP_IN_DMG" "$APP"; then
    pass "installed $APP"
else
    fail "ditto install failed"
fi
# Detach the DMG so its mounted Hexpad.app is no longer offered by
# LaunchServices in the post-install probe (step h).
if [[ "$MOUNTED" -eq 1 && -n "$MNT" ]]; then
    hdiutil detach "$MNT" >/dev/null 2>&1 || hdiutil detach -force "$MNT" >/dev/null 2>&1 || true
    MOUNTED=0
fi

# --- f) Cold launch ---
echo
echo "=== f) Cold launch ==="
if [[ "$OVERALL_FAIL" -eq 0 ]]; then
    WORK="$(mktemp -d "${TMPDIR:-/tmp}/hexpad-accept-work.XXXXXX")"
    PROBE_BIN="$WORK/window-probe"
    if ! xcrun swiftc -O "$PROBE_SRC" -o "$PROBE_BIN"; then
        fail "failed to compile window-probe.swift"
    else
        TMP_ROOT="${TMPDIR:-/tmp}"
        TMPFIX="$(mktemp -d "${TMP_ROOT%/}/hexpad-accept-XXXXXX")"
        FIXTURE="$TMPFIX/accept.txt"
        printf 'hexpad clean-install acceptance fixture\n' > "$FIXTURE"
        echo "fixture: $FIXTURE"

        if open -a "$APP" "$FIXTURE"; then
            pass "open -a $APP $FIXTURE exit=0"
        else
            fail "open -a launch failed"
        fi

        ONSCREEN_WINDOWS=0
        MAIN_WINDOWS=0
        TITLE_MATCH=-1
        PID=""
        for i in $(seq 1 20); do
            PID="$(find_hexpad_pids | head -n 1)"
            if [[ -n "$PID" && -x "$PROBE_BIN" ]]; then
                PROBE_OUT="$("$PROBE_BIN" "$PID" "accept.txt" 2>/dev/null || true)"
                OW="$(printf '%s\n' "$PROBE_OUT" | sed -n 's/^ONSCREEN-WINDOWS=\([0-9][0-9]*\).*/\1/p' | head -n 1)"
                MW="$(printf '%s\n' "$PROBE_OUT" | sed -n 's/^MAIN-WINDOWS=\([0-9][0-9]*\).*/\1/p' | head -n 1)"
                TM="$(printf '%s\n' "$PROBE_OUT" | sed -n 's/^TITLE-MATCH=\([-0-9][0-9]*\).*/\1/p' | head -n 1)"
                [[ -n "$OW" ]] && ONSCREEN_WINDOWS="$OW"
                [[ -n "$MW" ]] && MAIN_WINDOWS="$MW"
                [[ -n "$TM" ]] && TITLE_MATCH="$TM"
                if [[ "$MAIN_WINDOWS" -gt 0 ]]; then
                    break
                fi
            fi
            if [[ "$i" -lt 20 ]]; then
                sleep 1
            fi
        done
        echo "measured: pid=${PID:-none} ONSCREEN-WINDOWS=$ONSCREEN_WINDOWS MAIN-WINDOWS=$MAIN_WINDOWS TITLE-MATCH=$TITLE_MATCH"
        if [[ -n "$PID" && "$MAIN_WINDOWS" -gt 0 && "$TITLE_MATCH" != "0" ]]; then
            pass "cold launch window probe: ONSCREEN-WINDOWS=$ONSCREEN_WINDOWS MAIN-WINDOWS=$MAIN_WINDOWS TITLE-MATCH=$TITLE_MATCH"
        else
            fail "cold launch window probe: pid=${PID:-none} ONSCREEN-WINDOWS=$ONSCREEN_WINDOWS MAIN-WINDOWS=$MAIN_WINDOWS TITLE-MATCH=$TITLE_MATCH"
        fi

        # --- g) Recents ---
        echo
        echo "=== g) Recents ==="
        SESSION_JSON="$APP_SUPPORT/session.json"
        RECENTS_CHECK_OUT="$(python3 - "$SESSION_JSON" "$FIXTURE" <<'PY' 2>&1
import json, os, sys
path, fixture = sys.argv[1], sys.argv[2]
try:
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
except Exception as e:
    print("error=%s" % e)
    sys.exit(1)
recents = data.get("recents", []) if isinstance(data, dict) else []
ok = isinstance(recents, list) and fixture in recents
if not ok and isinstance(recents, list):
    real_fixture = os.path.realpath(fixture)
    ok = any(isinstance(r, str) and os.path.realpath(r) == real_fixture for r in recents)
print("recents=%s" % json.dumps(recents))
sys.exit(0 if ok else 1)
PY
)"
        RECENTS_RC=$?
        echo "session.json: $SESSION_JSON"
        printf '%s\n' "$RECENTS_CHECK_OUT" | sed 's/^/  /'
        if [[ "$RECENTS_RC" -eq 0 ]]; then
            RECENTS_OK="1"
            pass "recents contains fixture path: $FIXTURE"
        else
            RECENTS_OK="0"
            fail "recents does not contain fixture path: $FIXTURE"
        fi

        # --- h) Finder Open With ---
        echo
        echo "=== h) Finder Open With ==="
        run_regression
        HEXPAD_POST_INSTALL="${REG_ENTRIES:-unknown}"
        echo "open-with-regression output:"
        printf '%s\n' "$REG_OUT" | sed 's/^/  /'
        if [[ "$REG_RC" -eq 0 && "${REG_ENTRIES:-x}" == "1" ]]; then
            pass "post-install HEXPAD-ENTRIES=$HEXPAD_POST_INSTALL (tool exit $REG_RC)"
        else
            fail "post-install HEXPAD-ENTRIES=$HEXPAD_POST_INSTALL (tool exit $REG_RC), expected 1"
        fi
    fi
else
    echo "skipped: install failed"
fi

# --- i) Manual eyeball gate ---
echo
echo "=== i) Manual eyeball gate ==="
if [[ "$EYEBALL" -eq 1 ]]; then
    if [[ ! -t 0 ]]; then
        MANUAL_GATE="failed"
        fail "manual gate requested but stdin is not interactive"
    else
        echo "MANUAL GATE: confirm the Hexpad window showing accept.txt is visible on screen, then press Enter"
        if ! IFS= read -r answer; then
            MANUAL_GATE="failed"
            fail "manual gate: no input received"
        else
            case "$answer" in
                ""|y|Y|yes|YES|Yes)
                    MANUAL_GATE="confirmed"
                    pass "manual gate confirmed"
                    ;;
                *)
                    MANUAL_GATE="failed"
                    fail "manual gate not confirmed (input: $answer)"
                    ;;
            esac
        fi
    fi
else
    MANUAL_GATE="skipped"
    echo "manual eyeball gate skipped (--eyeball)"
fi

# --- j) Cleanup (normal-flow call; EXIT trap also covers early exits) ---
CLEANUP_DONE=0
cleanup_and_verify

print_summary
if [[ "$OVERALL_FAIL" -eq 0 ]]; then
    exit 0
fi
exit 1
