#!/bin/bash
# Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
SOURCE="$HERE/../../tweak/Sources/Shared/ShaderPort"
OUT="$(mktemp -d "${TMPDIR:-/tmp}/native-cards.XXXXXXXX")"
trap 'rm -f "$OUT/test"; rmdir "$OUT"' EXIT

xcrun --sdk macosx clang -O2 -fobjc-arc -Wall -Werror -I"$SOURCE" -I"$HERE" \
    -framework Foundation -framework CoreGraphics -framework CoreText -framework ImageIO \
    "$HERE/native-cards.m" "$SOURCE/SGPortCardDrawing.m" -o "$OUT/test"
"$OUT/test" "$HERE/../../tweak/CloverShaders/LockScreen"
