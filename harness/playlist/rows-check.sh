#!/bin/sh
# The playlist row checks (rows-check.m), run as an app in a simulator of its own, made for
# the run and deleted after it. Exits nonzero on a failed check.
#     THEOS=$HOME/theos ./rows-check.sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=${HARNESS_BUILD_DIR:-$HERE/build-rows}
rm -rf "$OUT"; mkdir -p "$OUT/gen"
for f in PlaylistField PlaylistHeader PlaylistRows PlaylistMenu PlaylistLiked LikedCovers; do
    "${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Playlist/$f.x" > "$OUT/gen/$f.m"
done

platform=${1:-simulator}
if [ "$platform" = catalyst ] || [ "$platform" = chips ]; then
    SDK=$(xcrun --sdk macosx --show-sdk-path)
    sh "$HERE/../prefs/mode-source.sh" "$SRC" > "$OUT/SGUIMode.m"
    set -- -target "$(uname -m)-apple-ios17.0-macabi" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
        "$HERE/control-assets.m" -iquote "$SRC/Core" "$OUT/SGUIMode.m"
    if [ "$platform" = chips ]; then
        set -- "$@" "$OUT/gen/PlaylistHeader.m" "$OUT/gen/PlaylistRows.m" \
            "$SRC/Redesigned/Kit/SGRPass.m" "$SRC/Redesigned/Kit/SGRChips.m"
    else
        set -- "$@" -DSGR_PLAYLIST_DETAIL "$HERE/creator-check.m" "$HERE/rows-check.m"
    fi
else
    SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
    set -- -target "$(uname -m)-apple-ios17.0-simulator" "$OUT/gen/PlaylistHeader.m" "$SRC"/Redesigned/Kit/SGRActionRow.m "$SRC"/Core/SGUIMode.m "$HERE/rows-check.m"
fi
set -- "$@" -fobjc-arc -g -O0 \
    -I"$SRC" -I"$SRC/Redesigned/Playlist" -I"$SRC/Redesigned/Kit" -I"$OUT" -isysroot "$SDK" -Wno-deprecated-declarations \
    "$HERE/stubs.m" \
    -I"$HERE/include" "$HERE/cover-stubs.m" "$OUT/gen/PlaylistLiked.m" "$OUT/gen/LikedCovers.m" \
    "$SRC"/Redesigned/Library/SGRLikedArtwork.m "$SRC"/Redesigned/Kit/SGRDrawnCover.m \
    "$SRC"/Redesigned/Playlist/PlaylistCover.m "$SRC"/Redesigned/Kit/SGRHeaderClip.m \
    "$SRC"/Shared/AnimatedArtwork/SGCoverMedia.m "$SRC"/Shared/AnimatedArtwork/SGMotionClip.m "$SRC"/Shared/AdBlock/Protobuf.m \
    -framework AVFoundation -framework CoreMedia -framework CoreVideo -framework ImageIO -framework PhotosUI -framework UniformTypeIdentifiers \
    "$SRC/Redesigned/Kit/SGRPlayingBarsView.m" "$HERE/../shared/bars-player.m" \
    "$OUT/gen/PlaylistField.m" "$OUT/gen/PlaylistMenu.m" \
    "$SRC"/Core/SGLog.m "$SRC"/Core/SGPrefs.m "$SRC"/Core/SGViewTree.m "$SRC"/Core/SG*Glass*.m \
    "$SRC/Core/SGVisualMode.m" "$SRC/Redesigned/Kit/SGRModeCover.m" \
    "$SRC"/Core/SGBackdrop.m "$SRC/Core/SGBackdropLuma.m" "$SRC"/Core/SGFlagForce.m "$SRC"/Core/SGLocalize.m "$HERE/../page-style-with-presenter-stubs.m" \
    "$SRC"/Redesigned/Kit/SGRTokens.m "$SRC"/Redesigned/Kit/SGRPalette.m "$SRC"/Redesigned/Kit/SGRField.m "$SRC"/Redesigned/Kit/SGRFlow.m "$SRC"/Redesigned/Kit/SGRFluid.m "$SRC"/Redesigned/Kit/SGRFluidGPU.m \
    "$SRC/Shared/TrackColors/TrackInk.m" \
    "$SRC"/Redesigned/Kit/SGRGlass.m "$SRC"/Redesigned/Kit/SGRGlyph.m "$SRC"/Redesigned/Kit/SGRRestyle.m \
    "$SRC"/Redesigned/Kit/SGRRollingDigits.m "$SRC"/Redesigned/Kit/SGRRefinements.m "$SRC"/Redesigned/Kit/SGRDownload.m "$SRC"/Redesigned/Kit/SGRHeaderInfo.m "$SRC"/Redesigned/Kit/SGRHeroVeil.m \
    "$SRC"/Redesigned/Kit/SGRSideways.m "$SRC"/Redesigned/Kit/SGRWide.m "$SRC"/Redesigned/Kit/SGRDiscView.m \
    "$SRC"/Redesigned/Kit/SGRedesign.m "$SRC"/Redesigned/Kit/SGRPress.m "$SRC"/Redesigned/Kit/SGRCoverViewer.m \
    -framework UIKit -framework QuartzCore -framework Metal -framework CoreGraphics -framework CoreImage -framework Foundation -framework Symbols -framework CoreText

if [ "$platform" = chips ]; then
    printf '"%s"\n' "$@" > "$OUT/chips.rsp"
    exit
fi
theme="$SRC/Redesigned/Theme/SGRTheme.x"
sed -n '/^static void preserveThemeFill(/,/^@end$/p; /^@implementation SGRThemePalette$/,/^@end$/p' \
    "$SRC/Redesigned/Theme/SGRThemePalette.m" > "$OUT/gen/theme-palette.inc"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Kit/SGRAmoled.x" > "$OUT/gen/SGRAmoled.m"
sed -n -e '/^static char sourceKey,/p' -e '/^typedef UIColor .*SGRInkRole/p' \
    -e '/^@interface SGRThemeShape /,/^static void setBinding(/{p;}' \
    -e '/^static void setBinding(/,/^}/{ /^static void setBinding(/!p; }' \
    -e '/^static UIColor \*source(/,/^}/p' -e '/^static BOOL neutral(/,/^}/p' \
    -e '/^static SGRInkRole inkRole(/,/^}/p' -e '/^static void captureBackground(/,/^}/p' \
    -e '/^static UIColor \*background(/,/^}/p' -e '/^UIColor \*SGRThemeBackgroundSource(/,/^}/p' \
    "$theme" > "$OUT/gen/theme-background.inc"
{
    echo '%hook UIView'
    sed -n '/^%hook UIView$/,/^%end$/ { /^- (void)setBackgroundColor:/,/^}/p; }' "$theme"
    echo '%end'
} > "$OUT/gen/theme-setter.x"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$OUT/gen/theme-setter.x" > "$OUT/gen/theme-setter.inc"
set -- "$@" -DSGR_ROWS_THEME "$OUT/gen/SGRAmoled.m"
APP="$OUT/PlaylistRows.app"
contents=$APP
if [ "$platform" = catalyst ]; then
    contents="$APP/Contents"
    mkdir -p "$contents/MacOS"
    xcrun clang "$@" "$HERE/../catalyst-start.c" -o "$APP/Contents/MacOS/PlaylistRows"
else
    mkdir -p "$APP"
    xcrun clang "$@" -o "$APP/PlaylistRows"
fi
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>PlaylistRows</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>app.retrine.harness.playlistrows</string>
<key>CFBundleVersion</key><string>1</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
<key>UIApplicationSupportsMultipleScenes</key><false/>
<key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneConfigurationName</key><string>Default</string>
<key>UISceneDelegateClassName</key><string>RowsScene</string>
</dict></array></dict></dict>
</dict></plist>
PLIST

if [ "$platform" = catalyst ]; then
    codesign -f -s - "$APP"
    CFFIXED_USER_HOME="$OUT" sh "$HERE/../launch-catalyst.sh" "$APP" '\[harness\] PASS rows' \
        --args -spotifyglass.redesign.glass.interactive YES
    CFFIXED_USER_HOME="$OUT" sh "$HERE/../launch-catalyst.sh" "$APP" '\[harness\] PASS rows' \
        --args -harness.below26 YES -spotifyglass.redesign.untested YES -spotifyglass.redesign.legacyglass YES -spotifyglass.redesign.glass.interactive YES
    exit
fi
TYPE=$(xcrun simctl list devicetypes | sed -n 's/.*(\(com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro\))$/\1/p' | head -1)
RUNTIME=$(xcrun simctl list runtimes available | sed -n 's/.* - \(com.apple.CoreSimulator.SimRuntime.iOS-[0-9-]*\)$/\1/p' | tail -1)
UDID=$(xcrun simctl create "PlaylistRows-$$" "$TYPE" "$RUNTIME")
trap 'xcrun simctl shutdown "$UDID" >/dev/null 2>&1; xcrun simctl delete "$UDID" >/dev/null 2>&1' EXIT
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" >/dev/null
# PlaylistHeader can cache the launch mode before any initializer in rows-check.m.
xcrun simctl install "$UDID" "$APP"
xcrun simctl launch --console-pty "$UDID" app.retrine.harness.playlistrows -spotifyglass.redesign YES > "$OUT/run.log" 2>&1 || { cat "$OUT/run.log"; exit 1; }
cat "$OUT/run.log"
grep -q "PASS rows" "$OUT/run.log" || { echo "FAILED: playlist rows"; exit 1; }
