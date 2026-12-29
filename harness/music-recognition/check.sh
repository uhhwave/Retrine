#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/retrine-recognition.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
xcrun --sdk macosx clang -Wall -Werror -fobjc-arc -Wl,-dead_strip -I"$SRC" \
    "$HERE/check.m" "$SRC/Shared/MusicRecognition/RecognitionSession.m" "$SRC/Shared/MusicRecognition/AudD.m" \
    "$SRC/Shared/MusicRecognition/MusicResults.m" "$SRC/Shared/VitrineDJ/SGDJRequest.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    -framework Foundation -o "$WORK/recognition"
"$WORK/recognition"
