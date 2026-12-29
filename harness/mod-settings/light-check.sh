#!/bin/sh
# The alerts the mod brings up over Spotify's dark pages, with the phone in Light Mode and in Dark Mode. Spotify's
# Info.plist sets no appearance and its window takes the system's, only its navigation stacks are dark, so the
# harness's Info.plist key goes and the app runs with `system` (main.m). In a simulator of the run's own, deleted
# after it, each alert is brought up through the real SGModPage, Pages.m and SGPageStyle.m, screenshotted, and the
# frame `look` logs is judged: its mean luminance over 0-255 must stay under DARK_MAX, which a light alert's glass
# (about 150) is far over and a dark one's (about 30) far under. Exits nonzero on a light alert.
#     THEOS=$HOME/theos ./light-check.sh        LIGHT_SHOTS=<dir> keeps the screenshots
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/mod-settings-light.XXXXXX")
UDID=
cleanup() {
    rm -rf "$WORK"
    if [ -n "$UDID" ]; then python3 "$HERE/../sim-pool.py" release "$UDID"; fi
}
trap cleanup EXIT
SHOTS=${LIGHT_SHOTS:-$WORK/png}
DARK_MAX=80
mkdir -p "$SHOTS"
OUT="$WORK/build" "$HERE/build.sh" >/dev/null
APP="$WORK/build/ModSettingsHarness.app"
plutil -remove UIUserInterfaceStyle "$APP/Info.plist"

UDID=$(python3 "$HERE/../sim-pool.py" create "ModSettingsLight-$$")
xcrun simctl install "$UDID" "$APP"

# name, kind (alert or popover), then the launch line's actions.
SCENARIOS="info:popover:row-checks alerts info
lock:popover:alerts lock
warn:alert:alerts toggle=0.1
restart:alert:restart
information:alert:alerts information"
FAILED=0
for MODE in light dark; do
    xcrun simctl ui "$UDID" appearance "$MODE"
    echo "$SCENARIOS" | while IFS=: read -r NAME KIND ACTIONS; do
        START=$(date '+%Y-%m-%d %H:%M:%S')
        # shellcheck disable=SC2086
        LAUNCH=$(xcrun simctl launch --terminate-running-process "$UDID" com.retrine.modsettingsharness \
            -AppleLanguages '(en)' -AppleLocale en_US system $ACTIONS "look=$KIND")
        EXPECTED_CLASS=UIAlertController
        [ "$KIND" = popover ] && EXPECTED_CLASS=SGInfoPanel
        LOOK=$(python3 - "$UDID" "$START" "${LAUNCH##*: }" "$MODE $NAME" "$EXPECTED_CLASS" <<'PY'
import subprocess, sys, time
device, start, pid, scenario, expected = sys.argv[1:]
ready = f"[harness] look {expected} controller "
failed = "[harness] FAIL"
predicate = f'processIdentifier == {int(pid)} AND (eventMessage CONTAINS "{ready}" OR eventMessage CONTAINS "{failed}")'
# Allow launch, scripted actions and log delivery outside HarnessWhen's 60-second deadline.
deadline = time.monotonic() + 90
while (remaining := deadline - time.monotonic()) > 0:
    log = subprocess.check_output(["xcrun", "simctl", "spawn", device, "log", "show", "--start", start,
                                   "--style", "compact", "--predicate", predicate], text=True, timeout=remaining)
    for line in log.splitlines():
        if failed in line:
            sys.exit(f"{scenario}: {line}")
        if ready in line:
            print(line)
            sys.exit(0)
    time.sleep(0.25)
sys.exit(f"{scenario}: FAIL timed out waiting for {expected} presentation")
PY
)
        xcrun simctl io "$UDID" screenshot "$SHOTS/$MODE-$NAME.png" >/dev/null 2>&1
        python3 - "$SHOTS/$MODE-$NAME.png" "$MODE $NAME" "$DARK_MAX" "$LOOK" "$EXPECTED_CLASS" <<'PY' || echo fail >> "$WORK/failed"
import re, sys
from PIL import Image
path, name, dark_max, look, expected = sys.argv[1], sys.argv[2], float(sys.argv[3]), sys.argv[4], sys.argv[5]
m = re.search(r'look (\S+) controller (\S+) presentation (\S+) frame \{\{([-\d.]+), ([-\d.]+)\}, \{([\d.]+), ([\d.]+)\}\} window (\d+)', look)
if not m or m.group(1) != expected:
    print(f'{name}: FAIL expected {expected} ({look!r})'); sys.exit(1)
image = Image.open(path).convert('L')
scale = image.width / float(m.group(8))
x, y, w, h = (float(v) * scale for v in m.group(4, 5, 6, 7))
crop = image.crop((int(x), int(y), int(x + w), int(y + h)))
mean = sum(crop.getdata()) / (crop.width * crop.height)
ok = mean < dark_max
print(f'{name}: {m.group(1)} controller {m.group(2)}, presentation {m.group(3)}, luminance {mean:.0f} {"dark" if ok else "FAIL light"}')
sys.exit(0 if ok else 1)
PY
    done
done
[ -f "$WORK/failed" ] && FAILED=1
[ "$FAILED" = 0 ] && echo "mod settings light: every alert dark"
exit "$FAILED"
