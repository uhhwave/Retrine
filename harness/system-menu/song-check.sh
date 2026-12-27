#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/song-menu.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
xcrun --sdk macosx swiftc -Xcc -I"$SRC" -import-objc-header "$SRC/Shared/SGSwiftBridge.h" \
    "$SRC/Shared/AlbumQueue/AlbumPage.swift" "$SRC/Shared/Player/SongMenuModel.swift" \
    "$HERE/song-model.swift" -o "$OUT/model"
"$OUT/model"
xcrun --sdk macosx clang -fobjc-arc -I"$SRC" -framework Foundation "$HERE/song-check.m" \
    "$SRC/Shared/Player/SongMenuAlbum.m" "$SRC/Shared/AdBlock/Protobuf.m" -o "$OUT/song-menu-album"
"$OUT/song-menu-album"
