#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=${HARNESS_BUILD_DIR:-"$HERE/build"}
mkdir -p "$OUT/tmp"
export CFFIXED_USER_HOME="$OUT/tmp"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -g -O0 -Wall -Werror -Wno-deprecated-declarations -I"$SRC" "$HERE/main.m" \
    "$SRC/Settings/SGPageStyle.m" "$SRC/Settings/SGRestartBar.m" "$SRC/Core/SGLocalize.m" "$SRC/Core/SGPrefs.m" \
    "$SRC/Core/SGLog.m" "$SRC/Core/SGFlagForce.m" "$SRC/Core/SGUIMode.m" "$SRC/Core/SGViewTree.m" "$SRC"/Core/SG*Glass*.m "$SRC/Core/SGBackdropLuma.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    -o "$OUT/settings-column"
"$OUT/settings-column"
