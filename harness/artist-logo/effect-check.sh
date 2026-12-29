#!/bin/bash
# The effects on an artist's logo (effect-check.m) in a Mac Catalyst app of their own: Artist/ArtistLogoEffect.m and
# ArtistLogoEffectHost.m over the real header, their Metal device, motion sensor and Reduce Motion answered by the check,
# with the real hook that tells of controllers coming and going (Kit/SGRHeaderAppearance.x). Needs THEOS for logos.pl.
#     bash harness/artist-logo/effect-check.sh
# EFFECT_PNG=<dir> writes a contact sheet of every effect to <dir>/effects.png as well.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d /tmp/retrine-logo-effect.XXXXXX)
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
APP="$OUT/LogoEffect.app"
mkdir -p "$APP/Contents/MacOS"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>effect-check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.artist.logo-effect-check</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" EffectScene
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Kit/SGRHeaderAppearance.x" > "$OUT/SGRHeaderAppearance.m"
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -O0 -g -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$SRC/Redesigned/Kit" -Wno-deprecated-declarations -Wno-incomplete-implementation -Wno-objc-property-implementation \
    -DSGR_LOGO_EFFECT_PROBE -DCMMotionManager=FixtureMotionManager -DMTLCreateSystemDefaultDevice=FixtureSystemDevice \
    -DUIAccessibilityIsReduceMotionEnabled=FixtureReduceMotion \
    "$HERE/../catalyst-start.c" "$HERE/effect-check.m" "$OUT/SGRHeaderAppearance.m" \
    "$SRC/Redesigned/Artist/ArtistLogoEffect.m" "$SRC/Redesigned/Artist/ArtistLogoEffectHost.m" \
    "$SRC/Redesigned/Kit/SGRHeaderInfo.m" "$SRC/Redesigned/Kit/SGRHeaderClip.m" "$SRC/Redesigned/Kit/SGRActionRow.m" \
    "$SRC/Redesigned/Kit/SGRGlass.m" "$SRC/Redesigned/Kit/SGRGlyph.m" "$SRC/Redesigned/Kit/SGRRestyle.m" \
    "$SRC/Redesigned/Kit/SGRDownload.m" "$SRC/Redesigned/Kit/SGRTokens.m" "$SRC/Redesigned/Kit/SGRPalette.m" \
    "$SRC/Redesigned/Kit/SGRRollingDigits.m" "$SRC/Redesigned/Kit/SGRRefinements.m" "$SRC/Settings/SGPageStyle.m" "$SRC/Core/SGBackdropLuma.m" \
    "$SRC/Core/SGLog.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLocalize.m" "$SRC/Core/SGGlass.m" "$SRC/Core/SGViewTree.m" \
    "$SRC/Core/SGLegacyGlass.m" "$SRC/Core/SGGlassTouch.m" "$SRC/Core/SGFlagForce.m" -Wl,-dead_strip \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework CoreImage -framework Foundation -framework Symbols \
    -framework CoreText -framework Metal -framework CoreMotion -framework AVFoundation -framework CoreMedia -framework CoreVideo \
    -o "$APP/Contents/MacOS/effect-check"
codesign -f -s - "$APP" > /dev/null 2>&1
run() {
    sh "$HERE/../launch-catalyst.sh" "$APP" "PASS artist logo effects, $1" --env "EFFECT_PNG=${EFFECT_PNG:-}" --args "$1"
}
run check
run plain
if [ -n "${EFFECT_PNG:-}" ]; then run sheet; fi
