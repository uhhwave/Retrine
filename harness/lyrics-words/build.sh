#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-lyrics-words.XXXXXX")
trap 'rm -rf "$OUT"' EXIT HUP INT TERM
SDK=$(xcrun --sdk macosx --show-sdk-path)
sed -n '/^static NSArray<NSString \*> \*correctionKeys(/,/^}/p' "$SRC/Redesigned/Lyrics/SGRKaraokeView+Actions.m" > "$OUT/corrections.inc"
xcrun -sdk macosx clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -Wall -I"$SRC" -I"$OUT" \
    "$HERE/check.m" "$SRC/Shared/LyricsSources/LyricsWordMatch.m" "$SRC/Shared/Lyrics/KaraokeTiming.m" \
    "$SRC/Shared/AdBlock/Protobuf.m" -framework UIKit -framework Foundation -framework NaturalLanguage -o "$OUT/lyrics-words"
"$OUT/lyrics-words"
