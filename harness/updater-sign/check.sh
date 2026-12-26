#!/bin/bash
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SIGNER="$HERE/../../tweak/Sources/App/About/Updater/Signer"
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-sign.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
export TMPDIR="$OUT/"
SSL=$(brew --prefix openssl@3)
xcrun clang -fobjc-arc -Wall -Wextra -Werror -I"$SSL/include" -L"$SSL/lib" -lcrypto \
    -I"$SIGNER" "$HERE/check.m" "$SIGNER/SGZSign.m" "$SIGNER/SGZMachO.m" \
    -framework Foundation -framework Security -o "$OUT/updater-sign"
APP="$OUT/RetrineUpdater/$(uuidgen)/Payload/Spotify.app"
EXT="$APP/PlugIns/WidgetExtension.appex"
PLAIN="$OUT/RetrineUpdater/$(uuidgen)/Payload/Spotify.app"
ACTION="$PLAIN/PlugIns/OpenInRetrine.appex"
FRAMEWORK="$APP/Frameworks/Library.framework"
LIB="$APP/Frameworks/Helper.dylib"
mkdir -p "$EXT" "$ACTION" "$FRAMEWORK/_CodeSignature"
echo stale > "$FRAMEWORK/_CodeSignature/CodeResources"
printf 'int main(void) {return 0;}\n' | xcrun --sdk iphoneos clang -target arm64-apple-ios16.0 \
    -Wl,-no_adhoc_codesign -x c - -o "$APP/Spotify"
cp "$APP/Spotify" "$EXT/WidgetExtension"
cp "$APP/Spotify" "$PLAIN/Spotify"
cp "$APP/Spotify" "$ACTION/OpenInRetrine"
printf 'int helper(void) {return 1;}\n' | xcrun --sdk iphoneos clang -target arm64-apple-ios16.0 \
    -dynamiclib -install_name '@rpath/Helper.dylib' -Wl,-no_adhoc_codesign -x c - -o "$LIB"
cp "$LIB" "$FRAMEWORK/Library"
echo content > "$FRAMEWORK/resource"
"$OUT/updater-sign" "$APP" "$PLAIN"
for file in "$LIB" "$FRAMEWORK" "$EXT" "$APP" "$ACTION" "$PLAIN"; do
    /usr/bin/codesign --verify --strict --verbose=2 "$file"
done
python3 - "$APP" "$EXT" "$PLAIN" "$ACTION" <<'PY'
import plistlib
import subprocess
import sys

def grants(bundle):
    return plistlib.loads(subprocess.check_output(["/usr/bin/codesign", "-d", "--entitlements", "-", "--xml", bundle]))

host, widget, plain, action = map(grants, sys.argv[1:])
assert host["keychain-access-groups"] == ["TEST123456.app.example.music"]
assert widget["keychain-access-groups"] == ["TEST123456.app.example.music.WidgetExtension"]
assert host["com.apple.security.application-groups"] == widget["com.apple.security.application-groups"] == ["group.app.example.widget"]
assert plain["keychain-access-groups"] == ["TEST123456.app.example.music"]
assert action["keychain-access-groups"] == ["TEST123456.app.example.music.openinretrine"]
assert "com.apple.security.application-groups" not in plain and "com.apple.security.application-groups" not in action
PY
echo tampered >> "$FRAMEWORK/resource"
if /usr/bin/codesign --verify --strict "$APP" 2>/dev/null; then
    echo 'nested resource tampering was not detected' >&2
    exit 1
fi
