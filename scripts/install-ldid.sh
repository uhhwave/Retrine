#!/usr/bin/env bash
set -euo pipefail
case "$(uname -sm)" in
  'Darwin arm64') asset=macosx_arm64; sha=5dff8e6b8d9dc3ff7226276c81e09930865f15381f54cb55b98b196a94c5ca50 ;;
  'Darwin x86_64') asset=macosx_x86_64; sha=9d46e0feedf96e399edfca09872802ba21e729f79c01927ad25ea2b0a35bca23 ;;
  'Linux x86_64') asset=linux_x86_64; sha=4b8862b2fefa2cd7fa8f88cb0310779619aeaa8c72d6aff22f019b470f2fa99a ;;
  'Linux aarch64') asset=linux_aarch64; sha=bddd525902f242d4cdf7aa40a7f0c2c85c42ab9440d58664251e8738ef0c565d ;;
  *) echo "unsupported ldid platform" >&2; exit 1 ;;
esac
if [ "$#" = 1 ]; then
  bin=$1
  mkdir -p "$bin"
elif [ "$#" = 0 ] && [ -n "${RUNNER_TEMP:-}" ] && [ -n "${GITHUB_PATH:-}" ]; then
  bin="$(mktemp -d "$RUNNER_TEMP/ldid.XXXXXX")"
else
  echo "usage: $0 [dest-dir] (directory required outside GitHub Actions)" >&2
  exit 1
fi
download="$(mktemp "$bin/.ldid.XXXXXX")"
trap 'rm -f "$download"' EXIT
curl -fsSL --max-time 60 --retry 2 -o "$download" \
  "https://github.com/ProcursusTeam/ldid/releases/download/v2.1.5-procursus7/ldid_$asset"
if command -v sha256sum >/dev/null; then
  printf '%s  %s\n' "$sha" "$download" | sha256sum -c -
elif command -v shasum >/dev/null; then
  printf '%s  %s\n' "$sha" "$download" | shasum -a 256 -c -
else
  python3 - "$download" "$sha" <<'PY'
import hashlib, pathlib, sys
if hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest() != sys.argv[2]:
    sys.exit("ldid SHA-256 mismatch")
PY
fi
chmod 755 "$download"
mv -f "$download" "$bin/ldid"
if [ "$#" = 0 ]; then
  echo "$bin" >> "$GITHUB_PATH"
fi
