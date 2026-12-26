#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/player-sides.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
clang -Wall -Werror -I"$SRC/Redesigned/Player" "$HERE/check.c" -lm -o "$OUT/player-sides-check"
"$OUT/player-sides-check"
