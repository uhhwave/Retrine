#!/bin/sh
set -eu
cd "$(dirname "$0")"
src=../../tweak/Sources
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun clang -fobjc-arc -Wall -Werror -I"$src" check.m "$src/Redesigned/Library/SGPinOrder.m" \
    "$src/Shared/AdBlock/Protobuf.m" -framework Foundation -o "$out/pin-order"
"$out/pin-order"
