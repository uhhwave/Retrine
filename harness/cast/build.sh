#!/bin/sh
# Builds and runs the Cast scan host check (Mac Catalyst, no simulator): Shared/Connect/CastScan.x through Logos.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=${OUT:-$HERE/build}
THEOS=${THEOS:-$HOME/theos}
SDK=$(xcrun --sdk macosx --show-sdk-path)
rm -rf "$OUT"; mkdir -p "$OUT/gen"
"$THEOS/bin/logos.pl" -c generator=internal "$SRC/Shared/Connect/CastScan.x" > "$OUT/gen/CastScan.m"
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -isystem "$SDK/System/iOSSupport/usr/include" \
    -fobjc-arc -g -O0 -I"$SRC" \
    "$HERE/main.m" "$OUT/gen/CastScan.m" "$SRC/Core/SGLog.m" \
    -framework UIKit -framework Foundation -o "$OUT/cast"
"$OUT/cast"
