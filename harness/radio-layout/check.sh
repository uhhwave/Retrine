#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/radio-layout.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
xcrun --sdk macosx clang -fobjc-arc -O0 -Wall -Wextra -Werror -I"$SRC" \
    "$HERE/check.m" "$SRC/Redesigned/Radio/RadioLayout.m" -framework Foundation -framework CoreGraphics -o "$OUT/radio-layout"
"$OUT/radio-layout"
