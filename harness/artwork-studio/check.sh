#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-studio.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
cc() {
    xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
        -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -Os -I"$SRC" "$@"
}
cc -Drenameat=fixtureRenameat -c "$SRC/Shared/AnimatedArtwork/SGArtistLogos.m" -o "$OUT/artist.o"
cc -Wl,-dead_strip -DSG_VERSION=\"fixture\" "$HERE/check.m" "$OUT/artist.o" \
    "$SRC/Redesigned/Theme/SGRThemeStore.m" \
    "$SRC/Shared/TrackColors/TrackColors.m" \
    "$SRC/Shared/ArtworkManager/SGArtworkStudio.m" "$SRC/Shared/ArtworkManager/SGArtworkRender.m" \
    "$SRC/Redesigned/ArtworkStudio/SGRArtworkManager.m" \
    "$SRC/Shared/ArtworkManager/SGArtworkItems.m" "$SRC/Shared/ArtworkManager/SGFolderCovers.m" \
    "$SRC/Shared/AnimatedArtwork/SGArtistLogoMedia.m" "$SRC/Shared/AnimatedArtwork/SGAlbumCovers.m" \
    "$SRC/Shared/AnimatedArtwork/SGCoverMedia.m" "$SRC/Shared/AnimatedArtwork/SGMotionTicket.m" \
    "$SRC/Shared/AnimatedArtwork/SGMotionClip.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    -framework UIKit -framework Foundation -framework CoreGraphics -framework ImageIO -framework Vision \
    -framework CoreImage -framework AVFoundation -framework CoreMedia -framework CoreVideo \
    -framework OSLog -framework UniformTypeIdentifiers -lz -o "$OUT/artwork-studio"
"$OUT/artwork-studio" "$OUT/home" seed
"$OUT/artwork-studio" "$OUT/home" directory
"$OUT/artwork-studio" "$OUT/home" symlink
"$OUT/artwork-studio" "$OUT/home" artist-failure
"$OUT/artwork-studio" "$OUT/home" artist-cleanup
"$OUT/artwork-studio" "$OUT/home" verify
"$OUT/artwork-studio" "$OUT/home" reopened
"$OUT/artwork-studio" "$OUT/recovery" seed-artists
status=0
"$OUT/artwork-studio" "$OUT/recovery" interrupt-adjustment || status=$?
if [ "$status" != 77 ]; then echo "expected pre-rename interruption, got $status" >&2; exit 1; fi
"$OUT/artwork-studio" "$OUT/recovery" remove-unrelated
status=0
"$OUT/artwork-studio" "$OUT/recovery" interrupt-deletion || status=$?
if [ "$status" != 78 ]; then echo "expected post-rename interruption, got $status" >&2; exit 1; fi
"$OUT/artwork-studio" "$OUT/recovery" recover-deletion
"$OUT/artwork-studio" "$OUT/off-centre" album-thumbnail
"$OUT/artwork-studio" "$OUT/folders" folder-save
"$OUT/artwork-studio" "$OUT/folders" folder-reopen
"$OUT/artwork-studio" "$OUT/folders" folder-after-removal
"$OUT/artwork-studio" "$OUT/folders" folder-corrupt
