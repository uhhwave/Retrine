#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/radio-ui.XXXXXX")
device=
trap 'if [ -n "$device" ]; then python3 "$HERE/../sim-pool.py" release "$device"; fi; rm -rf "$OUT"' EXIT
HARNESS_COMPOSED=1 OUT="$OUT/build" sh "$HERE/build.sh"
device=$(python3 "$HERE/../sim-pool.py" create "Radio-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
xcrun simctl install "$device" "$OUT/build/TabBarHarness.app"
python3 -B "$HERE/../sim-launch.py" "$device" com.vojta.tabbarharness radio -spotifyglass.language 1
