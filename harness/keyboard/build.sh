#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-keyboard.XXXXXX")
trap 'rm -rf "$OUT"' EXIT HUP INT TERM
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/Keyboard/Keyboard.x" > "$OUT/Keyboard.m"
sed -n '/^#pragma mark - volume$/,/^#pragma mark - destinations$/p' "$OUT/Keyboard.m" > "$OUT/volume.inc"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -O0 -Wall -Wextra -Werror -Wno-unused-parameter -I "$SRC" -I "$OUT" \
    "$HERE/volume-check.m" "$SRC/Core/SGLocalize.m" \
    -framework UIKit -framework Foundation -framework CoreGraphics -o "$OUT/volume-check"
"$OUT/volume-check"
