#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-stage.XXXXXX")
device=
trap 'if [ -n "$device" ]; then python3 "$HERE/../sim-pool.py" release "$device"; fi; rm -rf "$OUT"' EXIT
OUT="$OUT" sh "$HERE/build.sh"
codesign -f -s - "$OUT/StagePageHarness.app" >/dev/null
device=$(python3 "$HERE/../sim-pool.py" create "RetrineStage-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
xcrun simctl install "$device" "$OUT/StagePageHarness.app"
python3 -B "$HERE/../sim-launch.py" "$device" com.vojta.stagepageharness model=3 on check-page
python3 -B "$HERE/../sim-launch.py" "$device" com.vojta.stagepageharness model=3 on m9panel
