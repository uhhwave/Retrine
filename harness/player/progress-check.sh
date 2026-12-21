#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d /tmp/retrine-progress-check.XXXXXXXX)
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
sed -n -e '/^static const NSInteger kSeekNear =/,/^static CGFloat thumbCentre(/{ /^static CGFloat thumbCentre(/!p; }' \
       -e '/^static BOOL seekHeld(/,/^}/p' -e '/^static void holdSeek(/,/^}/p' \
       -e '/^static const NSUInteger kScrubUnitReach =/,/^}/p' -e '/^BOOL SGRPlayerScrubOwns(/,/^}/p' \
       -e '/^static CGFloat sliderShare(/,/^}/p' -e '/^static BOOL holdScrubRelease(/,/^}/p' \
       -e '/^@interface SGRBarStep /,/^static BOOL sameBarPixel(/{ /^static BOOL sameBarPixel(/!p; }' \
       -e '/^static BOOL sameBarPixel(/,/^}/p' \
       "$SRC/Redesigned/Player/PlayerControls.x" > "$OUT/seek-hold.inc"
sed -n -e '/^- (void)setValue:(float)value {$/,/^}/p' \
       -e '/^- (void)setValue:(float)value animated:(BOOL)animated {$/,/^}/p' \
       "$SRC/Redesigned/Player/PlayerControls.x" |
    sed -e '/^- (void)setValue:(float)value {$/,/^}/s/%orig;/[super setValue:value];/' \
        -e 's/%orig;/[super setValue:value animated:animated];/' > "$OUT/slider-setters.inc"
sed -n '/^static BOOL miniBarSlider(/,/^}/p' "$SRC/Redesigned/Player/PlayerControls.x" > "$OUT/mini-bar.inc"
sed -n '/^- (CGRect)thumbRectForBounds:(CGRect)bounds trackRect:(CGRect)track value:(float)value {$/,/^}/p' \
       "$SRC/Redesigned/Player/PlayerControls.x" |
    sed -e 's/%orig(bounds, track, minimum)/[super thumbRectForBounds:bounds trackRect:track value:minimum]/' \
        -e 's/%orig;/[super thumbRectForBounds:bounds trackRect:track value:value];/' > "$OUT/thumb-travel.inc"
sed -n '/^UIFont \*SGMonospacedDigitsFont(/,/^}/p' "$SRC/Settings/SGPageStyle.m" > "$OUT/digits.inc"
sed -n -e '/^static BOOL subclassable(/,/^#pragma mark - the class itself/p' \
       -e '/^static BOOL hasMonospacedDigits(/,/^void SGRTimeLabelLit(/{ /^void SGRTimeLabelLit(/!p; }' \
       "$SRC/Redesigned/Kit/SGRRestyle.m" >> "$OUT/digits.inc"
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$OUT" -I"$SRC" -I"$SRC/Redesigned/Player" \
    "$HERE/progress-check.m" -framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore -o "$OUT/progress"
"$OUT/progress"

# Exercise the actual geometry publisher and morph hooks without starting Spotify.
python3 - "$SRC/Redesigned/Player/PlayerField.x" "$HERE/settled-field-check.x" "$OUT/field.x" <<'PY'
from pathlib import Path
import sys
field, fixture, out = map(Path, sys.argv[1:])
source = field.read_text()
cache = source[source.index("static __weak SGRArtworkField *sg_field;"):source.index("SGRPlayerBackgroundKind SGRPlayerBackground(void)")]
init = "\n".join(line for line in source.splitlines() if "%init(SGRFieldMorphCoverage)" in line)
out.write_text(fixture.read_text().replace("FIELD_GEOMETRY", cache).replace("FIELD_INIT", init))
PY
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$OUT/field.x" > "$OUT/field.m"
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$HERE" -I"$HERE/.." \
    "$OUT/field.m" -framework UIKit -framework Foundation -framework CoreGraphics -o "$OUT/field"
"$OUT/field"
