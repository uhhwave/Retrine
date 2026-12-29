#!/bin/sh
# The Updates page's sections, its community links and its changelog out of a cached check, on an isolated
# simulator with no request to GitHub.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/retrine-update-page.XXXXXX")
udid=""
cleanup() {
    if [ -n "$udid" ]; then python3 "$here/../sim-pool.py" release "$udid"; fi
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 143' TERM INT
OUT="$work/build" sh "$here/build.sh" 1.0.0-beta.35
udid=$(python3 "$here/../sim-pool.py" create "Update-page-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
xcrun simctl install "$udid" "$work/build/UpdateHarness.app"
launch() {
    expected=$1; shift
    status=0
    python3 "$here/../sim-launch.py" "$udid" com.vojta.updateharness "$@" >"$work/result" 2>&1 || status=$?
    cat "$work/result"
    if [ "$status" -ne 0 ] || ! grep -Fq "$expected" "$work/result"; then
        echo "[harness] FAIL $*: launch status $status, expected '$expected'" >&2
        exit 1
    fi
}
launch 'update footers PASS' footers -spotifyglass.language 1
launch 'PASS update page refresh stops in background' background-check -spotifyglass.language 1
launch 'PASS new release sheet opens Updates' notice-cache-check -spotifyglass.language 1
launch 'PASS installer controls and lifecycle' installer -spotifyglass.language 1
for language in 1 2; do
    launch 'PASS installer settings card layout' layout-check -spotifyglass.language "$language"
    launch 'PASS Updates community section' community -spotifyglass.language "$language"
done
launch 'PASS cached page and one build-change request' cache-check -spotifyglass.language 1
launch 'PASS cached page and one build-change request' cache-check legacy -spotifyglass.language 1
