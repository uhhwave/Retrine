#!/bin/sh
set -e
SRC=${SRC:-$(cd "$(dirname "$0")/../../tweak/Sources" && pwd)}
OUT=${OUT:-$(dirname "$0")/build}
mkdir -p "$OUT"
for f in PlayerState BarAtLaunch; do
    "${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/Player/$f.x" > "$OUT/$f.m"
done
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios26.0-macabi" -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -g -O0 -Wall -I"$SRC" -I"$SRC/Shared/Player" "$(dirname "$0")/main.m" "$OUT/PlayerState.m" "$OUT/BarAtLaunch.m" \
    "$SRC/Shared/Player/PlayerVoice.m" "$SRC/Core/SGLog.m" -framework UIKit -framework CoreGraphics -o "$OUT/bar-at-launch"
for launch in song-first screen-first details-late nothing-played spotify-first already-shown later; do
    "$OUT/bar-at-launch" "$launch"
done
