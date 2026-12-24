#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
src="$here/../../tweak/Sources"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$src/Shared/Player/SpeedPitch.x" > "$out/SpeedPitch.m"
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -g -fsanitize=address \
    -isysroot "$sdk" -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" \
    -I"$out" -I"$src" -I"$src/Shared/Player" -Wno-deprecated-declarations \
    "$here/disposal.m" "$src/Shared/Player/SGMixerLimit.m" "$src/Shared/Player/SGTimePitch.m" \
    "$src/Shared/Player/SGTrimSilence.m" -framework Accelerate \
    -framework UIKit -framework Foundation -framework AVFoundation -framework AudioToolbox \
    -o "$out/disposal"
"$out/disposal"
