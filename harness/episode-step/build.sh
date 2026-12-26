#!/bin/sh
set -eu
cd "$(dirname "$0")"
SRC=../../tweak/Sources
mkdir -p build
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/Player/EpisodeOffer.x" > build/EpisodeOffer.m
xcrun --sdk macosx clang -fobjc-arc -O1 -Wall -Werror -I stub -I "$SRC" -I "$SRC/Shared/Player" -framework Foundation \
    main.m step-source.m ../sleep-timer/clock.m build/EpisodeOffer.m "$SRC/Shared/Player/SGPlace.m" \
    "$SRC/Shared/Player/SGFollowing.m" -o build/episode-step
build/episode-step
build/episode-step restarted
