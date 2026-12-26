#!/usr/bin/env bash
# Catalyst's iOS 26 headers expose newer-SDK-only declarations on hosts running newer Xcode.
set -u
cd "$(dirname "$0")/.." || exit 1
skip() { echo "sdk: iOS 26 header check skipped: $1"; exit 0; }
export THEOS=${THEOS:-$HOME/theos}
[ -x "$THEOS/bin/logos.pl" ] || skip "no Theos at $THEOS"
sdk=$(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null) || skip "no Xcode"
[ "${sdk%%.*}" -gt 26 ] || skip "Xcode already targets SDK $sdk"
SDK26=${SDK26:-$(find /Library/Developer/CommandLineTools/SDKs -maxdepth 1 -type d -name 'MacOSX26.*.sdk' 2>/dev/null | sort -V | tail -1)}
[ -d "$SDK26/System/iOSSupport" ] || skip "set SDK26 to a macOS 26 SDK with iOSSupport"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/retrine-sdk.XXXXXX") || exit 1
trap 'rm -rf "$WORK"' EXIT
export SDK26 WORK

check() {
    local file=$1 source=$1 name=${1//\//_} extra=()
    if [ "${file##*.}" = x ]; then
        source="$WORK/$name.m"
        "$THEOS/bin/logos.pl" -c generator=internal "$file" > "$source" || return 1
    fi
    case "$file" in
        */SGDSPCrossfeed.m) extra=(-isystem vendor/audio/libbs2b) ;;
        */SGDSPLiveprog.m) extra=(-isystem vendor/audio/wdl/eel2) ;;
        */ShaderPort/Draft.m) extra=(-Ivendor/clover-wgsl/include) ;;
    esac
    xcrun clang -fsyntax-only -target arm64-apple-ios16.0-macabi -isysroot "$SDK26" \
        -iframework "$SDK26/System/iOSSupport/System/Library/Frameworks" -isystem "$SDK26/System/iOSSupport/usr/include" \
        -D__AEREGISTRY__ -D__DATETIMEUTILS__ -fobjc-arc -Wall -Werror -ferror-limit=0 -fno-color-diagnostics -fno-caret-diagnostics \
        -Itweak/Sources -I"$(dirname "$file")" -F"$THEOS/vendor/lib" -I"$THEOS/include" -I"$THEOS/vendor/include" \
        -DSG_VERSION='"0"' -DSG_DRIVER=1 -DSG_CLOVER=1 -DSG_WIREGUARD=1 ${extra[@]+"${extra[@]}"} "$source" > "$WORK/$name.log" 2>&1 && return
    grep -q 'error:' "$WORK/$name.log" || { cat "$WORK/$name.log" >&2; return 1; }
    grep 'error:.*not available on macCatalyst' "$WORK/$name.log" | sed 's/^/Catalyst only, not counted: /'
    ! grep 'error:' "$WORK/$name.log" | grep -v 'not available on macCatalyst'
}
export -f check
if [ $# = 0 ]; then
    while IFS= read -r file; do set -- "$@" "$file"; done \
        < <(find tweak/Sources \( -name '*.m' -o -name '*.x' \) ! -name SGFlagList.m | sort)
fi
printf '%s\0' "$@" | xargs -0 -P "${JOBS:-6}" -n 1 bash -c 'check "$1"' _ || exit 1
echo "sdk: $# Objective-C files checked against $(basename "$SDK26")"
