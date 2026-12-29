#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
if [ "${HARNESS_DEVICE_PHASE:-}" != ipad ]; then
    sh "$HERE/lyrics-layout-catalyst.sh"
fi
if [ "${HARNESS_DEVICE_PHASE:-}" = catalyst ]; then exit 0; fi
OUT=$(mktemp -d /tmp/lyrics-layout-check.XXXXXX)
trap 'rm -rf "$OUT"' EXIT
python3 "$HERE/ipad-check.py" --screenshots "${PLAYER_SCREENSHOTS:-$OUT/frames}"
