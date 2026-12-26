#!/usr/bin/env bash
# Signs an IPA, or an app folder, with your own certificate and installs it on the paired iPhone, over USB
# or the network, through Xcode's devicectl.
#
#   scripts/install.sh out/<name>.ipa
#   scripts/install.sh out/quick/Payload/Spotify.app    # signed in place; scripts/quick.sh does this
#
# Put the certificate details in .signing.env (gitignored):
#   SIGN_P12=/path/to/cert.p12
#   SIGN_PROFILE=/path/to/profile.mobileprovision
#   SIGN_P12_PASSWORD=...
# With more than one iPhone paired, name the one to install to in .phone.env (gitignored, see
# .phone.env.example) as PHONE_UDID, or export PHONE_UDID for a single run.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/scripts/local-root.sh"
_signing_env="$(retrine_find_local "$ROOT" .signing.env || true)"
if [ -n "$_signing_env" ] && [ -f "$_signing_env" ]; then
  _signing_dir="$(dirname -- "$_signing_env")"
  if [ "$_signing_dir" = "$ROOT" ]; then
    . "$_signing_env"
  else
    _had_p12=0
    _saved_p12=""
    if [ "${SIGN_P12+x}" = x ]; then
      _had_p12=1
      _saved_p12="$SIGN_P12"
    fi
    _had_profile=0
    _saved_profile=""
    if [ "${SIGN_PROFILE+x}" = x ]; then
      _had_profile=1
      _saved_profile="$SIGN_PROFILE"
    fi
    unset SIGN_P12 SIGN_PROFILE
    . "$_signing_env"
    if [ "${SIGN_P12+x}" = x ]; then
      case "$SIGN_P12" in
        ""|/*) ;;
        *) SIGN_P12="$_signing_dir/$SIGN_P12" ;;
      esac
    elif [ "$_had_p12" = 1 ]; then
      SIGN_P12="$_saved_p12"
    fi
    if [ "${SIGN_PROFILE+x}" = x ]; then
      case "$SIGN_PROFILE" in
        ""|/*) ;;
        *) SIGN_PROFILE="$_signing_dir/$SIGN_PROFILE" ;;
      esac
    elif [ "$_had_profile" = 1 ]; then
      SIGN_PROFILE="$_saved_profile"
    fi
  fi
fi
unset _signing_env _signing_dir _had_p12 _saved_p12 _had_profile _saved_profile
. "$ROOT/scripts/with-phone"
_exported_udid="${PHONE_UDID-}"
load_phone_env "${PHONE_ENV:-.phone.env}"
SIGN_PROFILE="${PHONE_SIGN_PROFILE:-${SIGN_PROFILE-}}"
# A copy of .phone.env.example keeps the comment after the value; only the UDID before it counts.
PHONE_UDID="${_exported_udid:-${PHONE_UDID-}}"
PHONE_UDID="$(printf '%s' "${PHONE_UDID%%#*}" | tr -d '[:space:]')"
unset _exported_udid
: "${SIGN_P12:?set SIGN_P12 in .signing.env}" "${SIGN_PROFILE:?set SIGN_PROFILE in .signing.env}" "${SIGN_P12_PASSWORD:?set SIGN_P12_PASSWORD in .signing.env}"

IN="${1:?usage: $0 <ipa or .app folder>}"
[[ "$IN" = /* ]] || IN="$PWD/$IN"
cd "$ROOT"
# A folder is signed where it is, and zsign then re-signs only what changed since its last signing.
if [ -d "$IN" ]; then SIGNED="$IN"; else SIGNED="${IN%.ipa}-signed.ipa"; fi

command -v zsign >/dev/null || { echo "missing zsign -> brew install zsign" >&2; exit 1; }

# The bundle id has to equal the App ID of the profile. iOS may well install a mismatched pair, but
# MediaRemote launches the now playing app by its application-identifier entitlement rather than by
# CFBundleIdentifier, so tapping the lock screen card then asks for a bundle that does not exist and
# nothing opens. A bare wildcard allows the IPA's bundle id, but a prefixed wildcard only allows children.
PROFILE_PLIST="$(mktemp)"
trap 'rm -f "$PROFILE_PLIST"' EXIT
security cms -D -i "$SIGN_PROFILE" > "$PROFILE_PLIST" 2>/dev/null
APP_ID="$(plutil -extract Entitlements.application-identifier raw -o - "$PROFILE_PLIST" 2>/dev/null || true)"
APP_ID="${APP_ID#*.}"
if [[ "$APP_ID" == *.\* ]]; then APP_ID="${APP_ID%\*}client"; fi

sign() {  # sign [bundle id]
  echo "==> signing${1:+ as $1}"
  if [ -d "$IN" ]; then
    zsign -k "$SIGN_P12" -p "$SIGN_P12_PASSWORD" -m "$SIGN_PROFILE" ${1:+-b "$1"} "$IN" >/dev/null
  else
    if [ ! -f "$IN" ]; then
      echo "IPA input is not a regular file: $IN" >&2
      exit 1
    fi
    if [[ "$SIGNED" -ef "$IN" || -L "$SIGNED" ]]; then
      echo "unsafe signed IPA output path" >&2
      exit 1
    fi
    trap 'rm -f "$PROFILE_PLIST" "$SIGNED"' EXIT
    zsign -k "$SIGN_P12" -p "$SIGN_P12_PASSWORD" -m "$SIGN_PROFILE" ${1:+-b "$1"} -z 1 -o "$SIGNED" "$IN" >/dev/null
  fi
}

# devicectl promises its table only to humans; scripts read the JSON, which it keeps stable.
# One tab separated line per paired, physical iPhone: hardware UDID, marketing name, and its tunnel state,
# which reads "connected" over USB and "disconnected" when the phone is only paired, over the network.
phone_candidates() {  # json file
  python3 - "$1" <<'PY'
import json, sys
for device in json.load(open(sys.argv[1]))["result"]["devices"]:
    connection = device.get("connectionProperties") or {}
    hardware = device.get("hardwareProperties") or {}
    if connection.get("pairingState") != "paired" or connection.get("tunnelState") == "unavailable":
        continue
    if hardware.get("reality") != "physical" or hardware.get("deviceType") != "iPhone":
        continue
    if not hardware.get("udid"):
        continue
    print("\t".join([hardware["udid"], hardware.get("marketingName") or "iPhone",
                     connection.get("tunnelState") or "disconnected"]))
PY
}

# The phone to install to, as its hardware UDID: devicectl takes that one form for install, device info
# apps and device info processes alike.
phone() {
  local list candidates count
  if [ -n "$PHONE_UDID" ]; then printf '%s\n' "$PHONE_UDID"; return 0; fi
  list="$(mktemp)"
  xcrun devicectl list devices --json-output "$list" >/dev/null 2>&1 || { rm -f "$list"; return 0; }
  candidates="$(phone_candidates "$list")" || candidates=""
  rm -f "$list"
  count="$(printf '%s' "$candidates" | grep -c . || true)"
  case "$count" in
    0) return 0 ;;
    1) printf '%s\n' "$candidates" | cut -f1; return 0 ;;
  esac
  echo "more than one iPhone is paired; set PHONE_UDID in .phone.env to the one to install to:" >&2
  printf '%s\n' "$candidates" | awk -F'\t' '{ printf "  PHONE_UDID=%s  %s (%s)\n", $1, $2, $3 }' >&2
  return 1
}

# An install waits on the app while it runs, so a copy already on the phone is quit first.
quit_app() {
  [ -n "$APP_ID" ] && [ "$APP_ID" != "*" ] || return 0
  local udid="$UDID" apps procs pid
  apps="$(mktemp)"; procs="$(mktemp)"
  xcrun devicectl device info apps --device "$udid" --bundle-id "$APP_ID" --json-output "$apps" >/dev/null 2>&1 || true
  xcrun devicectl device info processes --device "$udid" --json-output "$procs" >/dev/null 2>&1 || true
  pid="$(python3 - "$apps" "$procs" <<'PY' 2>/dev/null || true
import json, sys
apps = json.load(open(sys.argv[1]))["result"]["apps"]
if apps:
    for p in json.load(open(sys.argv[2]))["result"]["runningProcesses"]:
        if p.get("executable", "").startswith(apps[0]["url"]):
            print(p["processIdentifier"])
            break
PY
)"
  rm -f "$apps" "$procs"
  [ -n "$pid" ] || return 0
  echo "==> quitting the running app ($pid)"
  xcrun devicectl device process terminate --device "$udid" --pid "$pid" >/dev/null 2>&1 || true
}

prune_install_deltas() {
  python3 - "$APP_ID" "$SIGNED" <<'PY'
import os, plistlib, re, shutil, sys, zipfile
from pathlib import Path

root = os.environ.get("COREDEVICE_DELTA_CACHE_ROOT")
if root is None:
    home = os.environ.get("HOME")
    if not home:
        sys.exit()
    root = home + "/Library/Containers/com.apple.CoreDevice.CoreDeviceService/Data/Library/Caches/AppInstallationBinaryDeltas"
root = Path(root)
if not root.is_absolute() or root.is_symlink() or root.resolve() == Path("/") or not root.is_dir():
    sys.exit()

bundle_id, signed = sys.argv[1:]
if bundle_id in ("", "*"):
    if os.path.isdir(signed):
        data = (Path(signed) / "Info.plist").read_bytes()
    else:
        with zipfile.ZipFile(signed) as ipa:
            names = [n for n in ipa.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", n)]
            if len(names) != 1:
                sys.exit()
            data = ipa.read(names[0])
    bundle_id = plistlib.loads(data).get("CFBundleIdentifier")

if isinstance(bundle_id, str) and re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", bundle_id):
    shutil.rmtree(root / bundle_id, ignore_errors=True)
PY
}

UDID="$(phone)" || exit 1
[ -n "$UDID" ] || { echo "no paired iPhone over USB or the network" >&2; exit 1; }
python3 - "$PROFILE_PLIST" "$UDID" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as stream:
    profile = plistlib.load(stream) or {}
if "ProvisionedDevices" in profile:
    devices = profile["ProvisionedDevices"]
    if not isinstance(devices, list) or sys.argv[2] not in devices:
        sys.exit("Selected iPhone UDID is not in the signing profile's ProvisionedDevices")
PY
if [ -n "$APP_ID" ] && [ "$APP_ID" != "*" ]; then sign "$APP_ID"; else sign; fi
quit_app
echo "==> installing $SIGNED to $UDID"
out="$(xcrun devicectl device install app --device "$UDID" "$SIGNED" 2>&1)" || { printf '%s\n' "$out" | grep -iE "error|reason|description" | head -5 >&2; exit 1; }
prune_install_deltas 2>/dev/null || true
printf '%s\n' "$out" | awk '/installationURL/ { url = $0 } END { if (url) print url }'
