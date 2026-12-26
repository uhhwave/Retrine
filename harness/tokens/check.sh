#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/tokens.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -isystem "$SDK/System/iOSSupport/usr/include" \
    -fobjc-arc -g -O0 -Wall -Werror -I"$SRC" "$HERE/check.m" "$SRC/Redesigned/Kit/SGRTokens.m" \
    -framework UIKit -framework CoreGraphics -framework QuartzCore -framework Foundation -o "$OUT/tokens"
"$OUT/tokens"
