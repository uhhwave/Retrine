#!/usr/bin/env bash
# Rebuilds the tweak alone and installs it in the app the last full build made: seconds of compiling and
# signing instead of minutes of unpacking, injecting and zipping.
#
#   scripts/quick.sh            (make quick)
#
# The last out/*.ipa from scripts/pipeline.sh is kept unpacked in out/quick/, and unpacked again when a
# newer one is built. Only spotifyglass.dylib and Retrine.bundle change: the extension, the App Group shim, a
# plist or an icon needs the full pipeline (make install).
set -euo pipefail
export WIREGUARD="${WIREGUARD-1}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CACHE="$ROOT/out/quick"
IPA="$(ls -t "$ROOT"/out/*.ipa 2>/dev/null | grep -v -- '-signed\.ipa$' | head -1 || true)"
REF="$IPA"
# With the IPA moved away, the app already unpacked from it still serves.
if [ -z "$IPA" ]; then
  [ -f "$CACHE/.from" ] || { echo "no IPA in out/: run the full build once (make install)" >&2; exit 1; }
  IPA="$(cat "$CACHE/.from")"
  REF="$CACHE/.from"
fi

# Only the full pipeline rebuilds the extensions, App Group shim and companion.
inputs=("$ROOT"/{extension,plist,icons}
        "$ROOT"/tweak/Sources/Shared/LiveActivity/{LiveActivityShared,AppShortcuts}.swift
        "$ROOT"/tweak/Sources/Shared/Navigation/LinkURL.{h,m}
        "$ROOT"/scripts/{build-extension.sh,extension-plist.py,build-appgroups.sh,merge-appintents.py})
if [ "${PIXIE:-1}" = 1 ]; then
  inputs+=("$ROOT"/NativeDownloads/{src,targets,tools})
fi
stale=""
for input in "${inputs[@]}"; do
  [ -e "$input" ] || continue
  stale="$(find "$input" -name __pycache__ -prune -o -type f \
    ! -name '*.pyc' ! -name '*.pyo' ! -name .DS_Store -newer "$REF" -print -quit)"
  [ -z "$stale" ] || break
done
if [ -n "$stale" ]; then
  printf 'changed since the last full build, which make quick does not rebuild:\n%s\nrun make install once\n' "$stale" >&2
  exit 1
fi

if [ ! -f "$CACHE/.from" ] || [ "$IPA" -nt "$CACHE/.from" ] || [ "$(cat "$CACHE/.from")" != "$IPA" ]; then
  echo "==> unpacking $IPA"
  rm -rf "$CACHE"
  mkdir -p "$CACHE"
  unzip -q "$IPA" -d "$CACHE"
  # The App Store's DRM records, which a decrypted app does not need, and which make the phone refuse the
  # patch install devicectl does for a folder ("did not supply a new SINF").
  find "$CACHE/Payload" -type d -name SC_Info -prune -exec rm -rf {} +
  printf '%s' "$IPA" > "$CACHE/.from"
fi
APP="$(ls -d "$CACHE"/Payload/*.app | head -1)"
# The flag catalog is read out of the Spotify IPA by the full build; an app built before it carried the
# table in the dylib, which this build no longer has.
[ -f "$APP/Retrine.bundle/flags.plist" ] || { echo "the cached app has no flag catalog: run make install once" >&2; exit 1; }

cached_pixie=0
[ ! -f "$APP/Frameworks/SpotifyAudioProbe.dylib" ] || cached_pixie=1
if [ "$cached_pixie" != "${PIXIE:-1}" ]; then
  echo "cached app has PIXIE=$cached_pixie; run make install PIXIE=${PIXIE:-1} to change it" >&2
  exit 1
fi

if [ "$WIREGUARD" = 1 ]; then
  python3 -B "$ROOT/scripts/spotify-transport-scan.py" "$APP" --wireguard-compatible
fi

# A build with FLEX carries the phone driver (tweak/Makefile, SG_DRIVER). tweak/Makefile's
# .link-mode handles relinking on SG_DRIVER/WIREGUARD switches while reusing cached objects.
DRIVER=0
[ -f "$APP/Frameworks/autoflex.dylib" ] && DRIVER=1

# The linked dylib is taken from Theos's objects, with no .deb packed around it.
echo "==> building tweak"
env -u MAKELEVEL gmake -C "$ROOT/tweak" SG_DRIVER="$DRIVER" >/dev/null
[ "$cached_pixie" = 0 ] || python3 -B "$ROOT/scripts/check-pixie.py" "$ROOT/tweak/.theos/obj/spotifyglass.dylib"

# The dylib as cyan puts it in the app: Substrate found through the app's Frameworks.
DYLIB="$APP/Frameworks/spotifyglass.dylib"
cp "$ROOT/tweak/.theos/obj/spotifyglass.dylib" "$DYLIB"
install_name_tool -change /Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate \
  @rpath/CydiaSubstrate.framework/CydiaSubstrate "$DYLIB" 2>/dev/null

bash "$ROOT/scripts/sync-bundle.sh" "$APP/Retrine.bundle"
NOTICE="$APP/Retrine.bundle/WireGuard-THIRD_PARTY_LICENSES.txt"
if [ "$WIREGUARD" = 1 ]; then
  cp "$ROOT/WireGuard/THIRD_PARTY_LICENSES.txt" "$NOTICE"
  cp "$ROOT/WireGuard/build/libsgwg.dylib" "$APP/Frameworks/"
else
  rm -f "$APP/Frameworks/libsgwg.dylib"
fi

exec "$ROOT/scripts/install.sh" "$APP"
