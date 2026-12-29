#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/retrine-remote-settings.XXXXXX")
UDID=
cleanup() {
    if [ -n "$UDID" ]; then python3 "$HERE/../sim-pool.py" release "$UDID"; fi
    rm -rf "$WORK"
}
trap cleanup EXIT
OUT="$WORK/build" WEB_REMOTE_HARNESS=1 sh "$HERE/../mod-settings/build.sh"
UDID=$(python3 "$HERE/../sim-pool.py" create "WebRemote-$$")
xcrun simctl install "$UDID" "$WORK/build/ModSettingsHarness.app"
python3 -B "$HERE/../sim-launch.py" "$UDID" com.retrine.modsettingsharness -AppleLanguages '(en)' -AppleLocale en_US
