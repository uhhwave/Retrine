#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/motion-policy.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
cc -std=c11 -I"$SRC" "$HERE/frame-clock.c" -o "$OUT/frame-clock"
"$OUT/frame-clock"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" \
    "$HERE/check.m" "$SRC/Redesigned/Kit/SGRTokens.m" "$SRC/Redesigned/Kit/SGRMotionPolicy.m" \
    "$SRC/Shared/Haptics/SGFeedback.m" -framework UIKit -framework Foundation -o "$OUT/motion-policy-check"
"$OUT/motion-policy-check"
