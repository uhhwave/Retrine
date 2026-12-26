#!/bin/sh
set -eu
cd "$(dirname "$0")"
SRC=../../tweak/Sources
mkdir -p build
xcrun --sdk macosx clang -fobjc-arc -O1 -Wall -Werror -I ../sleep-timer/stub -I "$SRC" -framework Foundation \
    main.m ../sleep-timer/clock.m "$SRC/Shared/Player/PodcastChapters.m" "$SRC/Shared/AdBlock/Protobuf.m" -o build/podcast-chapters
build/podcast-chapters
