#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-web-remote.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
sed '/^static const NSUInteger queueLimit/,$!d; /^static BOOL perform(/,/^}/d; /^- (void)listen {/,$d' \
    "$SRC/Shared/WebRemote/WebRemote.m" > "$OUT/remote.inc"
echo '@end' >> "$OUT/remote.inc"
xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -I"$SRC" -I"$OUT" -DSG_REMOTE_LOOPBACK=1 \
    "$HERE/check.m" "$SRC/Shared/WebRemote/SGRemoteHTTP.m" \
    "$SRC/Shared/WebRemote/SGRemotePlayback.m" -framework Foundation -framework Security -framework Network -o "$OUT/retrine-web-remote"
python3 -B "$HERE/check.py" "$OUT/retrine-web-remote" "$SRC/../layout/Library/Application Support/Retrine.bundle/WebRemote"
