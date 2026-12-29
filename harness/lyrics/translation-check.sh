#!/bin/sh
# translation-check.sh: the lyrics menu's translation checks (translation-check.m) built for Mac Catalyst and run on
# the Mac, no simulator. Prints PASS and FAIL lines and exits nonzero on failure.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=${HARNESS_SOURCE_DIR:-$(cd "$HERE/../.." && pwd)/tweak/Sources}
OUT=${HARNESS_BUILD_DIR:-$(mktemp -d /tmp/lyrics-translation-check.XXXXXX)}
trap 'rm -rf "$OUT"' EXIT
APP=$OUT/Check.app
mkdir -p "$APP/Contents/MacOS"
SDK=$(xcrun --sdk macosx --show-sdk-path)
ACTIVITY=-DSG_LYRICS_TRANSLATION_ACTIVITY
if [ "${SG_LYRICS_CLOCK_ONLY:-0}" = 1 ]; then ACTIVITY=; fi
# As build.sh: main.m drives the real Keep screen on row, which stubs.m includes from here.
sed -n '/^#pragma mark - Keep screen on/,$p' "$SRC/Redesigned/Lyrics/LyricsTools.m" > "$OUT/awake-row-under-check.inc"
sed '/^#pragma mark - Keep screen on/,$d' "$SRC/Redesigned/Lyrics/LyricsTools.m" > "$OUT/tools.m"
sed -n '/^BOOL SGRPlayerLyricsAvailable(void) {/,/^}/p' "$SRC/Redesigned/Player/PlayerLyrics.x" > "$OUT/lyrics-available.inc"
sed '/^%hook /,$d' "$SRC/Shared/Player/PlayerEvents.x" > "$OUT/lyrics-player-events.inc"
sed -n '/^SGModRow \*SGSliderRow(/,/^}/p' "$SRC/Settings/SGModPageRows.inc" > "$OUT/lyrics-style.inc"
sed -n '/^typedef void (\^SGRLookChange)/,/^static void presentStyleSheet(/{ /^static void presentStyleSheet(/!p; }' "$SRC/Redesigned/Lyrics/LyricsLookSettings.m" >> "$OUT/lyrics-style.inc"
sed -n '/^static BOOL appleMusicMarks(/,/^}/p' "$HERE/../lyrics-page/main.m" >> "$OUT/lyrics-style.inc"
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -g -O0 -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$OUT" -I"$SRC" -I"$SRC/Redesigned/Lyrics" -I"$SRC/Shared/Player" -Wall -Wno-deprecated-declarations \
    "$HERE/main.m" "$HERE/../scene.m" "$HERE/stubs.m" "$HERE/translation-check.m" "$HERE/../sing/button/sing-stubs.m" \
    "$HERE/../catalyst-start.c" $ACTIVITY -DSG_HARNESS_LYRICS_TOOLS "$OUT/tools.m" "$HERE/tools-stubs.m" "$SRC/Shared/Player/PlayerVoice.m" \
    "$SRC"/Shared/LyricsSources/LyricsRequest.m "$SRC"/Shared/LyricsSources/LyricsHosts.m \
    "$SRC"/Redesigned/Lyrics/LyricsSourceControl.m -framework UniformTypeIdentifiers \
    "$SRC"/Redesigned/Lyrics/AutoTranslatorName.m \
    $( [ -f "$SRC"/Redesigned/Lyrics/SGRKaraokeLayout.m ] && echo "$SRC"/Redesigned/Lyrics/SGRKaraokeLayout.m ) \
    $( [ -f "$SRC"/Redesigned/Lyrics/WordStudy.m ] && echo "$SRC"/Redesigned/Lyrics/WordStudy.m "$HERE"/study-stubs.m ) \
    "$HERE"/auto-source.m $( [ -f "$SRC"/Redesigned/Lyrics/TranslationStatusView.m ] && echo "$SRC"/Redesigned/Lyrics/TranslationStatusView.m ) "$HERE"/karaoke-source.m "$SRC"/Redesigned/Lyrics/LyricsText.m "$SRC"/Redesigned/Lyrics/LyricsLook.m "$SRC"/Redesigned/Lyrics/LyricsStyle.m \
    "$SRC"/Redesigned/Lyrics/SongLanguage.m "$SRC"/Redesigned/Lyrics/MeaningSheet.m "$SRC"/Redesigned/Lyrics/SGRSingButton.m \
    "$SRC"/Shared/Lyrics/KaraokeTiming.m "$SRC"/Shared/Lyrics/Romanise.m "$SRC"/Shared/Lyrics/LyricsLanguage.m \
    "$SRC"/Shared/LyricsMeanings/Meanings.m "$SRC"/Shared/LyricsSources/SongMatch.m "$SRC"/Shared/AdBlock/Protobuf.m "$SRC"/Shared/LyricsSources/SGTTML.m \
    "$SRC"/Redesigned/Kit/SGRTokens.m "$SRC"/Redesigned/Kit/SGRGlass.m "$HERE"/download-source.m "$SRC"/Redesigned/Kit/SGRRestyle.m "$SRC"/Redesigned/Kit/SGRRollingDigits.m "$SRC"/Redesigned/Kit/SGRRefinements.m "$SRC/Core/SGBackdropLuma.m" "$HERE/../page-style-with-presenter-stubs.m" "$HERE"/translation-scene.m \
    "$SRC"/Core/SGLog.m "$SRC"/Core/SGPrefs.m "$SRC"/Core/SGLocalize.m "$SRC"/Core/SG*Glass*.m \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework CoreText -framework Foundation \
    -framework Symbols -framework NaturalLanguage -o "$APP/Contents/MacOS/Check"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.vojta.lyricsharness.translationcheck</string>
<key>CFBundleVersion</key><string>1</string>
<key>UIApplicationSceneManifest</key><dict>
  <key>UIApplicationSupportsMultipleScenes</key><false/>
  <key>UISceneConfigurations</key><dict>
    <key>UIWindowSceneSessionRoleApplication</key><array><dict>
      <key>UISceneConfigurationName</key><string>Default</string>
      <key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
    </dict></array>
  </dict>
</dict>
</dict></plist>
PLIST
mkdir -p "$APP/Contents/Resources"
cp "$HERE/fixtures/plain.lrc" "$HERE/fixtures/static.txt" "$HERE/fixtures/duet.ttml" "$APP/Contents/Resources/"
codesign -f -s - "$APP" >/dev/null 2>&1
if [ "${SG_LYRICS_CLOCK_ONLY:-0}" = 1 ]; then
    sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS live lyrics frame rate: unset, off, on' \
        --args -ApplePersistenceIgnoreState YES -song plain -frameRateCheck 1
    sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS plain idle, pause and zero-speed holds, timed replacement without redundant holds' \
        --args -ApplePersistenceIgnoreState YES -song static -plainIdle 1
else
    # AppKit's restore-windows prompt after an interrupted run blocks scene connection.
    set -- -ApplePersistenceIgnoreState YES -translationCheck 1
    if [ "${SG_LYRICS_PROGRESSIVE_BACKING_ONLY:-0}" = 1 ]; then set -- "$@" -progressiveBackingOnly 1; fi
    sh "$HERE/../launch-catalyst.sh" "$APP" '0 failed' \
        ${SG_LYRICS_TIMED_IDLE_ONLY+--env "SG_LYRICS_TIMED_IDLE_ONLY=$SG_LYRICS_TIMED_IDLE_ONLY"} \
        ${SG_LYRICS_MODEL_BUDGET_ONLY+--env "SG_LYRICS_MODEL_BUDGET_ONLY=$SG_LYRICS_MODEL_BUDGET_ONLY"} \
        ${SG_LYRICS_ROUND_ONE_ONLY+--env "SG_LYRICS_ROUND_ONE_ONLY=$SG_LYRICS_ROUND_ONE_ONLY"} \
        ${SG_LYRICS_WRAP_ONLY+--env "SG_LYRICS_WRAP_ONLY=$SG_LYRICS_WRAP_ONLY"} \
        ${SG_LYRICS_REVIEW_ONLY+--env "SG_LYRICS_REVIEW_ONLY=$SG_LYRICS_REVIEW_ONLY"} \
        --args "$@"
fi
