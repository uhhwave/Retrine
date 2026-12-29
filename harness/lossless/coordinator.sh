#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
src="$here/../../tweak/Sources"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
for name in Lossless LosslessQuality SGSourceEvents; do
    "${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$src/Shared/Lossless/$name.x" \
        | sed "s/_logosLocalCtor_/_logosLocalCtor_${name}_/g" > "$out/$name.inc"
done
sdk=$(xcrun --sdk macosx --show-sdk-path)
mkdir "$out/Lossless"
for layout in mono stereo; do
    ffmpeg -v error -f lavfi -i "anullsrc=r=44100:cl=$layout" -t 6 -c:a alac -metadata title=Recording "$out/$layout.m4a"
done
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -g -fsanitize=address \
    -isysroot "$sdk" -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -I"$out" -I"$src" -I"$src/Shared/Lossless" -Wno-objc-property-implementation \
    "$here/coordinator.m" -framework UIKit -framework Foundation -framework AVFoundation -framework AudioToolbox -o "$out/check"
"$out/check"
LOSSLESS_OFF=1 "$out/check"
sh "$here/capture-race.sh"
