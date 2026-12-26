#!/bin/bash
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
OPENSSL=$(brew --prefix openssl@3)
SRC="$HERE/../../tweak/Sources"
xcrun clang -fobjc-arc -Wall -Werror -DSG_DRIVER=1 -I"$SRC" \
    -I"$OPENSSL/include" -L"$OPENSSL/lib" -lcrypto \
    "$HERE/check.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLog.m" \
    -framework Foundation -framework Security -o "$OUT/updater-cert"
"$OUT/updater-cert"
