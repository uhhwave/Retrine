#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/retrine-drawer.XXXXXX")
UDID=
cleanup() {
    rm -rf "$WORK"
    if [ -n "$UDID" ]; then python3 "$HERE/../sim-pool.py" release "$UDID"; fi
}
trap cleanup EXIT
OUT="$WORK/build" sh "$HERE/build.sh"
UDID=$(python3 "$HERE/../sim-pool.py" create "Drawer-$$")
xcrun simctl install "$UDID" "$WORK/build/ModSettingsHarness.app"
for look in keep redesign; do
    log=$(xcrun simctl launch --console-pty --terminate-running-process "$UDID" com.retrine.modsettingsharness \
        -AppleLanguages '(en)' -AppleLocale en_US "$look" rows 2>&1) || { printf '%s\n' "$log"; exit 1; }
    printf '%s\n' "$log"
    printf '%s\n' "$log" | grep -q '\[harness\] rows PASS'
done
