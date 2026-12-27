#!/bin/sh
# Builds the lyrics clip harness for the Mac: the clip renderer as the tweak compiles it, and main.m. motion.m
# times the words over moving artwork against SGMotionClip.m's cut, which needs Protobuf.m to link. scenes.m
# checks Messages and Vinyl. SRC=<tree> builds another source tree.
set -e
cd "$(dirname "$0")"
OUT=${OUT:-build}
SRC=${SRC:-"../../tweak/Sources"}
mkdir -p "$OUT"
set -- "$SRC/Shared/LockScreenLyrics/SGLyricsClip.m"
drawing="$SRC/Shared/LockScreenLyrics/SGLyricsClipDrawing.m"
if [ -f "$drawing" ]; then
    set -- "$@" "$drawing"
fi
# The Lock screen page's preview (lockscreen.m), in a tree that has it.
look="$SRC/Shared/AnimatedArtwork/SGLockScreenLook.m"
if [ -f "$look" ]; then
    set -- "$@" -DLYRICS_CLIP_LOCKSCREEN=1 lockscreen.m "$look"
fi
xcrun --sdk macosx clang -fobjc-arc -O2 -Wno-deprecated-declarations -I "$SRC" \
    -framework Foundation -framework AVFoundation -framework CoreMedia -framework CoreVideo -framework CoreImage \
    -framework CoreText -framework CoreGraphics -framework ImageIO -framework UniformTypeIdentifiers -framework Accelerate \
    -framework AppKit \
    main.m motion.m scenes.m "$@" \
    "$SRC/Shared/LyricsBackground/LyricsBackground.m" \
    "$SRC/Shared/AnimatedArtwork/SGMotionClip.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    -o "$OUT/lyrics-clip"
