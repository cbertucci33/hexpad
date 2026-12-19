#!/usr/bin/env bash
# Open With LaunchServices registration regression harness.
#
# Note: build products get re-registered by `xcodebuild test`
# (RegisterWithLaunchServices), so after a test run use `--fix` (or expect
# HEXPAD-ENTRIES>1 on a developer machine).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROBE_SRC="$SCRIPT_DIR/open-with-probe.swift"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"

FIX=0
EXPECTED="/Applications/Hexpad.app"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --fix)
            FIX=1
            shift
            ;;
        --expected)
            if [[ $# -lt 2 ]]; then
                echo "error: --expected requires a path" >&2
                exit 2
            fi
            EXPECTED="$2"
            shift 2
            ;;
        --expected=*)
            EXPECTED="${1#--expected=}"
            shift
            ;;
        *)
            echo "error: unknown argument: $1" >&2
            echo "usage: $0 [--fix] [--expected <app-path>]" >&2
            exit 2
            ;;
    esac
done

TMPDIR_WORK="$(mktemp -d "${TMPDIR:-/tmp}/hexpad-open-with.XXXXXX")"
cleanup() {
    rm -rf "$TMPDIR_WORK"
}
trap cleanup EXIT

FIXTURE="$TMPDIR_WORK/fixture.txt"
printf 'hexpad open-with regression fixture\n' > "$FIXTURE"

PROBE_BIN="$TMPDIR_WORK/open-with-probe"
if ! xcrun swiftc -O "$PROBE_SRC" -o "$PROBE_BIN"; then
    echo "error: failed to compile probe" >&2
    exit 1
fi

ENTRIES_FILE="$TMPDIR_WORK/entries.txt"

probe() {
    "$PROBE_BIN" "$FIXTURE" > "$ENTRIES_FILE"
    local count
    count="$(wc -l < "$ENTRIES_FILE" | tr -d '[:space:]')"
    echo "--- offered Hexpad apps ($count) ---"
    cat "$ENTRIES_FILE"
    echo "HEXPAD-ENTRIES=$count"
}

evaluate() {
    local count
    count="$(wc -l < "$ENTRIES_FILE" | tr -d '[:space:]')"
    local ok=1
    if [[ "$count" -ne 1 ]]; then
        ok=0
    else
        local only
        only="$(head -n 1 "$ENTRIES_FILE")"
        if [[ "$only" != "$EXPECTED" ]]; then
            ok=0
        fi
    fi
    if [[ "$ok" -eq 1 ]]; then
        echo "PASS: exactly one offered app: $EXPECTED"
        return 0
    fi
    echo "FAIL: expected exactly one offered app ($EXPECTED), got $count:"
    while IFS= read -r entry; do
        [[ -z "$entry" ]] && continue
        if [[ "$entry" != "$EXPECTED" ]]; then
            echo "  offending: $entry"
        else
            echo "  expected/duplicate: $entry"
        fi
    done < "$ENTRIES_FILE"
    return 1
}

probe
if ! evaluate; then
    if [[ "$FIX" -ne 1 ]]; then
        exit 1
    fi
    echo "--- fixing: unregistering entries other than $EXPECTED ---"
    while IFS= read -r entry; do
        [[ -z "$entry" ]] && continue
        if [[ "$entry" != "$EXPECTED" ]]; then
            echo "unregister: $entry"
            "$LSREGISTER" -u "$entry" || echo "warning: lsregister -u failed for $entry" >&2
        fi
    done < "$ENTRIES_FILE"
    echo "--- re-probing after fix ---"
    probe
    if evaluate; then
        exit 0
    else
        exit 1
    fi
fi

if [[ "$FIX" -eq 1 ]]; then
    # Already clean; still honor --fix semantics of re-probing after removing
    # any offending entries (there are none to remove).
    echo "--- fixing: no entries to unregister ---"
    echo "--- re-probing after fix ---"
    probe
    if evaluate; then
        exit 0
    else
        exit 1
    fi
fi

exit 0
