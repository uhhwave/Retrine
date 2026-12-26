#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pixie-settings.XXXXXX")
UDID=
cleanup() {
    rm -rf "$WORK"
    if [ -n "$UDID" ]; then python3 "$HERE/../sim-pool.py" release "$UDID"; fi
}
trap cleanup EXIT
OUT="$WORK/build" PIXIE_HARNESS=1 sh "$HERE/../mod-settings/build.sh"
UDID=$(python3 "$HERE/../sim-pool.py" create "PixieSettings-$$")
xcrun simctl install "$UDID" "$WORK/build/ModSettingsHarness.app"
for look in native redesign; do
    setup=
    if [ "$look" = redesign ]; then setup=redesign; fi
    log=$(xcrun simctl launch --console-pty --terminate-running-process "$UDID" com.retrine.modsettingsharness \
        -AppleLanguages '(en)' -AppleLocale en_US -spotifyglass.language 1 $setup pixie pixie-check 2>&1) || { printf '%s\n' "$log"; exit 1; }
    printf '%s\n' "$log"
    printf '%s\n' "$log" | grep -q '\[harness\] Pixie settings PASS'
done
