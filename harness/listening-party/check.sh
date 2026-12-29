#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/retrine-party.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
xcrun --sdk macosx clang -Wall -Werror -fobjc-arc -DSG_WIREGUARD=1 -I"$SRC" \
    "$HERE/check.m" "$SRC/Shared/ListeningParty/PartyProtocol.m" \
    "$SRC/Shared/ListeningParty/PartySync.m" "$SRC/Shared/ListeningParty/PartySession.m" \
    -framework Foundation -o "$WORK/party"
"$WORK/party"
