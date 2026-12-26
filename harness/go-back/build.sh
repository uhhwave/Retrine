#!/bin/sh
set -eu
cd "$(dirname "$0")"
SRC=../../tweak/Sources
mkdir -p build
xcrun --sdk macosx clang -fobjc-arc -O1 -Wall -Werror -I "$SRC" -framework Foundation \
    main.m "$SRC/Shared/Player/SGFollowing.m" -o build/go-back
build/go-back
