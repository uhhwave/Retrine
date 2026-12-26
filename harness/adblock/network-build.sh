#!/bin/sh
# Transport-boundary check; an isolated source copy supports mutation testing.
set -eu
cd "$(dirname "$0")"
SRC=$(cd ../../tweak/Sources && pwd)
OUT=$(mktemp -d /tmp/retrine-adnetwork.XXXXXX)
trap 'rm -rf "$OUT"' EXIT HUP INT TERM
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "${ADNETWORK_SOURCE:-$SRC/Shared/AdBlock/AdNetwork.x}" > "$OUT/AdNetwork.m"
xcrun --sdk macosx clang -fobjc-arc -fblocks -O0 -finstrument-functions -Wall -Werror -I "$OUT" -I shim -I ../shared/foundation -I "$SRC/Shared/AdBlock" \
    network-check.m "$SRC/Shared/AdBlock/Protobuf.m" -framework Foundation -o "$OUT/network-check"
export CFFIXED_USER_HOME="$OUT/home"
users="$CFFIXED_USER_HOME/Library/Application Support/Users"
mkdir -p "$users/a" "$users/b" "$users/c/pending-tracking.pb" "$OUT/outside"
ln -s "$OUT/outside" "$users/link"
touch "$users/a/prefs" "$users/c/pending-tracking.pb/keep" "$OUT/outside/pending-tracking.pb"
for upsells in 0 1; do
    HIDE_ADS=0 FAKE_PREMIUM=0 HIDE_UPSELLS=$upsells MESSAGES=1 "$OUT/network-check"
done
for ads in 0 1; do
    for premium in 0 1; do
        HIDE_ADS=$ads FAKE_PREMIUM=$premium "$OUT/network-check"
    done
done
for ads in 0 1; do
    touch "$users/a/pending-tracking.pb" "$users/b/pending-tracking.pb"
    HIDE_ADS=$ads FAKE_PREMIUM=0 REAL_SESSION=1 "$OUT/network-check"
    for account in a b; do
        if [ "$ads" = 1 ]; then
            test ! -e "$users/$account/pending-tracking.pb"
        else
            test -f "$users/$account/pending-tracking.pb"
        fi
    done
    test -f "$users/a/prefs"
    test -f "$users/c/pending-tracking.pb/keep"
    test -f "$OUT/outside/pending-tracking.pb"
done
