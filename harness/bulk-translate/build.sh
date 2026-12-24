#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p build
SRC=../../tweak/Sources
TARGET="$(uname -m)-apple-macos13.0"
xcrun --sdk macosx swiftc -target "$TARGET" -parse-as-library -emit-object \
    "$SRC/Shared/LyricsTranslation/TranslationLanguage.swift" -o build/TranslationLanguage.o
xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -target "$TARGET" -I"$SRC" \
    build/TranslationLanguage.o -L"$(dirname "$(xcrun --find swiftc)")/../lib/swift/macosx" \
    -L"$(xcrun --sdk macosx --show-sdk-path)/usr/lib/swift" -framework NaturalLanguage \
    check.m "$SRC/Redesigned/BulkTranslation/BulkSession.m" "$SRC/Redesigned/BulkTranslation/BulkTracks.m" \
    "$SRC/Redesigned/BulkTranslation/BulkLyrics.m" "$SRC/Shared/LyricsSources/LyricsRequest.m" "$SRC/Shared/LyricsSources/LyricsHosts.m" \
    "$SRC/Shared/Lyrics/KaraokeTiming.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    "$SRC/Shared/LyricsSources/LyricsWordMatch.m" \
    "$SRC/Shared/ContextMenu/MenuLayout.m" -framework Foundation -o build/bulk-translate-check
build/bulk-translate-check
xcrun --sdk macosx swiftc -target "$TARGET" \
    "$SRC/Shared/LyricsTranslation/TranslationLanguage.swift" check-language.swift -o build/check-language
build/check-language
