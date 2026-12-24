#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
src="$here/../../tweak/Sources"
out=$(mktemp -d "${TMPDIR:-/tmp}/retrine-trim.XXXXXX")
trap 'rm -rf "$out"' EXIT
xcrun clang -O2 -Wall -dynamiclib "$here/calls.m" -install_name @executable_path/calls.dylib -o "$out/calls.dylib"
xcrun clang -fobjc-arc -O2 -Wall -Werror -I"$src" -framework Foundation -framework AudioToolbox -framework Accelerate \
    "$here/main.m" "$src/Shared/Player/SGTrimSilence.m" "$out/calls.dylib" -o "$out/trim-silence"
"$out/trim-silence"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$src/Shared/Player/SpeedPitch.x" > "$out/SpeedPitch.m"
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -O1 -isysroot "$sdk" \
    -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" -I"$out" -I"$src" -I"$src/Shared/Player" \
    -Wno-deprecated-declarations -Wno-objc-property-implementation "$here/clock.m" \
    "$src/Shared/Player/SGTimePitch.m" "$src/Shared/Player/SGTrimSilence.m" "$src/Shared/Player/SGMixerLimit.m" \
    "$src/Shared/Sing/SGSingStage.m" \
    -framework UIKit -framework Foundation -framework AudioToolbox -framework Accelerate -o "$out/clock"
"$out/clock"
