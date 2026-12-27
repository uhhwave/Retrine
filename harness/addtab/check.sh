#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/addtab.XXXXXX")
device=
trap 'if [ -n "$device" ]; then python3 "$HERE/../sim-pool.py" release "$device"; fi; rm -rf "$WORK"' EXIT
OUT="$WORK/build" sh "$HERE/build.sh"
runtime=$(xcrun simctl list runtimes available | sed -n 's/.* - \(com.apple.CoreSimulator.SimRuntime.iOS-[0-9-]*\)$/\1/p' | tail -1)
check() {
    device=$(python3 "$HERE/../sim-pool.py" create "TabEditor-$$" "$1" "$runtime")
    xcrun simctl install "$device" "$WORK/build/AddTabHarness.app"
}
run() {
    expected=$1
    shift
    xcrun simctl launch --terminate-running-process --console-pty "$device" com.retrine.addtabharness "$@" >"$WORK/run.log" 2>&1 || { cat "$WORK/run.log"; exit 1; }
    grep -F "$expected" "$WORK/run.log" || { cat "$WORK/run.log"; exit 1; }
}
if [ "${HARNESS_DEVICE_PHASE:-}" != ipad ]; then
    check com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro
    run 'PASS credits artist dispatch' credits
    run 'PASS drag after stock shrink' stock-shrink
    run 'PASS organizer drafts and empty-group drag' organizer
    run 'PASS navbar preview split geometry' navbar verify
    run 'PASS preset glyphs by page alias' aliases
    run 'PASS preset glyphs by stale stock titles' stale-titles
    run 'PASS split-only preview and repeated labels-cell reuse' audit
    run 'PASS Add a Tab with the selected SF Symbol' added check-run
    python3 "$HERE/../sim-pool.py" release "$device"
    device=
fi
if [ "${HARNESS_DEVICE_PHASE:-}" = iphone ]; then exit 0; fi
source=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for group in json.load(sys.stdin)["devices"].values() for d in group if d["name"] == "iPad Pro 13-inch (M5)"))')
device=$(python3 "$HERE/../sim-pool.py" clone "TabEditor-$$" "$source")
xcrun simctl install "$device" "$WORK/build/AddTabHarness.app"
xcrun simctl ui "$device" content_size accessibility-extra-large
run 'PASS organizer drafts and empty-group drag' organizer
