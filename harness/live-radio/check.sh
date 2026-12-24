#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/live-radio.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -fobjc-arc -Wall -Werror "$HERE/check.m" \
    "$SRC/Redesigned/Radio/RadioCatalog.m" "$SRC/Redesigned/Radio/RadioPlayer.m" \
    -framework Foundation -o "$OUT/live-radio"
"$OUT/live-radio"
