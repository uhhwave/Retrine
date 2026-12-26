#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/legacy-tabs.XXXXXX")
device=
cleanup() {
    if [ -n "$device" ]; then python3 "$here/../sim-pool.py" release "$device"; fi
    rm -rf "$work"
}
trap cleanup EXIT
xcrun --sdk macosx clang -fobjc-arc -framework Foundation -I"$here/../../tweak/Sources/Redesigned/Navbar" "$here/legacy-geometry.m" -o "$work/geometry"
"$work/geometry"
xcrun --sdk macosx clang -O2 -I"$here/../../tweak/Sources/Redesigned/Navbar" "$here/ink-check.c" -o "$work/ink"
"$work/ink"
xcrun --sdk macosx clang -I"$here/../../tweak/Sources/Redesigned/Navbar" "$here/minimize-check.c" -o "$work/minimize"
"$work/minimize"
HARNESS_LEGACY=1 HARNESS_COMPOSED=1 OUT="$work/build" sh "$here/build.sh"
device=$(python3 "$here/../sim-pool.py" create "LegacyTabs-$$")
xcrun simctl install "$device" "$work/build/TabBarHarness.app"
python3 - "$device" <<'PY'
import subprocess, sys
for args in [('start-page','-spotifyglass.startPage','tab:search'), ('start-page','-spotifyglass.startPage','custom'),
             ('trio','material'), ('trio','material','scrub','cancel'), ('trio','material','scrub','commit'),
             ('single',), ('five',), ('five','rail'), ('regular','five','material'), ('five','opaque'), ('five','material','opaque')]:
    try:
        # Leave room for the app's 60-second HARNESS_AWAIT diagnostic after launch.
        r = subprocess.run(['xcrun','simctl','launch','--console',sys.argv[1],'com.vojta.tabbarharness','legacy',*args],
                           stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=90,text=True)
    except subprocess.TimeoutExpired as exc:
        sys.stderr.buffer.write(exc.stdout or b'')
        raise
    expected = '[harness] PASS forced Legacy scrub' if 'scrub' in args else '[harness] PASS forced Legacy'
    if 'start-page' in args: expected = '[harness] PASS start page'
    if r.returncode or expected not in r.stdout:
        sys.exit(r.stdout)
    print('PASS forced Legacy:',*args)
PY
