#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/player-layout.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
{
    sed -n '/^static const CGFloat SGRPlayerSideMargin =/p' "$SRC/Redesigned/Player/Player.h"
    sed -n '/^static char kMarginInsetKey/,/^void SGRPlayerHoldMargin/{p;}; /^void SGRPlayerHoldMargin/,/^}/{ /^void SGRPlayerHoldMargin/!p; }' "$SRC/Redesigned/Player/PlayerFooter.x"
} > "$OUT/margins.inc"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$OUT" \
    "$HERE/check.m" "$HERE/fixture.m" "$SRC/App/About/SGDiagnosticRedaction.m" "$SRC/Core/SGPrefs.m" \
    -framework UIKit -framework Foundation -framework CoreGraphics -o "$OUT/player-layout"
"$OUT/player-layout" "$OUT"
"$OUT/player-layout" "$OUT" relaunch
