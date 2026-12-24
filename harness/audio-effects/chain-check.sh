#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/retrine-effects.XXXXXX")
udid=""
cleanup() {
    if [ -n "$udid" ]; then python3 "$here/../sim-pool.py" release "$udid"; fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 143' TERM INT
OUT="$work/build" sh "$here/build-sim.sh"
udid=$(python3 "$here/../sim-pool.py" create "Audio-effects-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
xcrun simctl install "$udid" "$work/build/AudioEffectsHarness.app"
status=0
python3 "$here/../sim-launch.py" --timeout 240 "$udid" com.vojta.audioeffectsharness >"$work/result" 2>&1 || status=$?
cat "$work/result"
if [ "$status" -ne 0 ] || ! grep -Fq 'all passed: 0 failed' "$work/result"; then
    echo "[harness] FAIL audio effects chain: launch status $status" >&2
    exit 1
fi
