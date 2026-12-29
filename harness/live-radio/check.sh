#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/live-radio.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
sed -n '/^static NSDictionary \*radioInfo(/,/^}/p' "$SRC/Redesigned/Radio/RadioStream.m" > "$OUT/radio-info.inc"
sed -n '/^- (void)showStations:/,/^}/p' "$SRC/Redesigned/Radio/RadioBrowser.m" > "$OUT/show-stations.inc"
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -I"$OUT" -fobjc-arc -Wall -Werror "$HERE/check.m" \
    "$SRC/Redesigned/Radio/RadioCatalog.m" "$SRC/Redesigned/Radio/RadioPlayer.m" \
    "$SRC/Redesigned/Radio/RadioTransport.m" "$SRC/Redesigned/Radio/RadioDirectory.m" -framework Network -framework Security \
    -framework Foundation -framework MediaPlayer -framework AVFoundation -framework CoreMedia -lz -o "$OUT/live-radio"
CFFIXED_USER_HOME="$OUT" "$OUT/live-radio"
