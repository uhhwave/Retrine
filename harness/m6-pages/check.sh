#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/m6-pages.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
xcrun clang -fobjc-arc -Wall -Werror -I"$SRC" \
    "$HERE/check.m" \
    "$SRC/Redesigned/Library/SGRLibraryFilter.m" \
    "$SRC/Shared/AdBlock/Protobuf.m" \
    -framework Foundation -framework CoreGraphics \
    -o "$OUT/m6-pages"
"$OUT/m6-pages"
