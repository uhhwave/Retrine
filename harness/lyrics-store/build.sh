#!/bin/sh
# Production store, lyric models and credit registry, without Spotify or home-folder data.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
BUILD=${HARNESS_BUILD_DIR:-$(mktemp -d /tmp/fix-offline-lyrics.XXXXXX)}
trap 'rm -rf "$BUILD"' EXIT HUP INT TERM
SDK=$(xcrun --sdk macosx --show-sdk-path)
printf '%s\n' '#import "Shared/LyricsSources/LyricsCreditRegistry.m"' > "$BUILD/credit-registry.inc"
xcrun -sdk macosx clang -target $(uname -m)-apple-ios17.0-macabi -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -g -Wall -I"$SRC" -I"$SRC/Shared/Lyrics" -I"$BUILD" \
    -DSG_LYRICS_PUBLICATION_TEST -DSG_VERSION=\"0.0.0\" "$HERE/main.m" "${LYRICS_STORE_SOURCE:-$SRC/Shared/Lyrics/LyricsStore.m}" "$SRC/Shared/LyricsSources/LyricsRequest.m" "$SRC/Shared/LyricsSources/LyricsHosts.m" "$SRC/Core/SGFileHash.m" "$SRC/Core/SGFolderLimit.m" \
    "$SRC/Shared/LyricsSources/LyricsModels.m" "$SRC/Shared/Lyrics/KaraokeTiming.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    -framework Foundation -framework UIKit "$SRC/Core/SGDataRoot.m" -o "$BUILD/lyrics-store"
"$BUILD/lyrics-store"
