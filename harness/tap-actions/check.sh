#!/bin/sh
# The double taps and holds, the tabs found by identity and the start page, on the Mac: check.m says what.
set -eu
cd "$(dirname "$0")"
SRC=${SRC:-$(cd ../../tweak/Sources && pwd)}
sh ../native-player/gesture-routing.sh "$SRC/Shared/Gestures/Gestures.x"
OUT=$(mktemp -d "${TMPDIR:-/tmp}/tap-actions.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
for f in Shared/Gestures/TapActions.x Shared/Navigation/StartPage.x; do
    "${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/$f" > "$OUT/$(basename "$f" .x).m"
done
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -Wall -Werror \
    -I"$SRC" -I"$SRC/Shared/Gestures" -I"$SRC/Shared/Navigation" check.m "$OUT/TapActions.m" "$OUT/StartPage.m" \
    "$SRC/Shared/Gestures/TapActionStore.m" "$SRC/Shared/Gestures/GestureZones.m" \
    "$SRC/Shared/Navigation/BarTabs.m" "$SRC/Shared/Navigation/StockNavbar.m" "$SRC/Shared/Navigation/TabRoute.m" \
    "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLocalize.m" "$SRC/Core/SGViewTree.m" \
    -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics -o "$OUT/tap-actions-check"
"$OUT/tap-actions-check" taps
"$OUT/tap-actions-check" stock
# The setting is read as the tweak loads, so each start is a launch of its own.
"$OUT/tap-actions-check" opens -spotifyglass.startPage tab:search
"$OUT/tap-actions-check" open-already -spotifyglass.startPage tab:home
"$OUT/tap-actions-check" added -spotifyglass.startPage added-tab
"$OUT/tap-actions-check" hidden -spotifyglass.startPage tab:search
for way in touched-before-links queue create recognition; do
    "$OUT/tap-actions-check" "$way" -spotifyglass.startPage added-tab
done
for way in link activity shortcut connect-notification connect-shortcut taken-over touch tap-unseen notification push; do
    "$OUT/tap-actions-check" "$way" -spotifyglass.startPage tab:search
done
