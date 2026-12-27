#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/retrine-dropdown.XXXXXX")
device=
cleanup() {
    if [ -n "$device" ]; then python3 "$here/../sim-pool.py" release "$device"; fi
    rm -rf "$work"
}
trap cleanup EXIT
HARNESS_BUILD_DIR="$work/build" sh "$here/build.sh"
device=$(python3 "$here/../sim-pool.py" --minimum 17.4 create "RetrineDropdown-$$")
xcrun simctl install "$device" "$work/build/SystemMenuHarness.app"
python3 - "$device" "$here/../sim-launch.py" <<'PY'
import subprocess, sys
legacy = ["-harness.below26", "YES", "-spotifyglass.redesign.untested", "YES"]
for flags, cases in (
    # Quick actions before a header arrives must not inherit live player rows.
    ([], ["beside"]),
    ([], ["star"]),
    ([], ["lyrics-switch", "lyrics-missing"]),
    # Close releases the request without ever supplying rows.
    ([], ["player-late-header-close", "player-late-header-pick", "player-late-header"]),
    ([], ["delayed-menu-pick", "delayed-menu-close", "player-presenter"]),
    ([], ["create", "layout-open"]),
    ([], ["songs", "songcredits", "songreuse", "songnever", "songplayer"]),
    (legacy, ["legacy-create", "legacy-create-deferred", "legacy-create-replace", "legacy-create-naming"]),
    (legacy, ["legacy-create-direct-interrupt", "legacy-create-direct-hold", "legacy-create-direct-naming",
              "legacy-create-direct-wrapped-naming"]),
    (legacy, ["legacy-create-self-dismiss"]),
    (legacy, ["legacy-replace"]),
    (legacy, ["legacy-reopen-album", "legacy-reopen-late", "legacy-reopen-player", "cover-repeat"]),
    ([], ["pinned-icons"]),
    ([], ["chapters", "nochapters"]),
):
    result = subprocess.run([sys.executable, sys.argv[2], "--timeout", str(45 * len(cases)), sys.argv[1],
                             "com.retrine.systemmenuharness", *flags, ",".join(cases)], stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True)
    log = result.stdout
    done = [line.split("[harness] done ")[1] for line in log.splitlines() if "[harness] done " in line]
    if result.returncode or "[harness] FAIL" in log or done != cases:
        sys.exit(f"{cases}: app status {result.returncode}\n{log}")
    for case in cases:
        print("PASS", case, flush=True)
PY
