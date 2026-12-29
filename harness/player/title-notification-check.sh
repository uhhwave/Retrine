#!/bin/sh
# Run the real landscape controller on Mac Catalyst; no simulator or network backend.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
LOGOS=${THEOS:-$HOME/theos}/bin/logos.pl
OUT=$(mktemp -d "${TMPDIR:-/tmp}/player-title-check.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
APP=$OUT/Check.app
mkdir -p "$APP/Contents/MacOS"
printf '#import "landscape-lifecycle.h"\n#define UIDevice LandscapeDevice\n' > "$OUT/PlayerLandscape.m"
"$LOGOS" -c generator=internal "$SRC/Redesigned/Player/PlayerLandscape.x" >> "$OUT/PlayerLandscape.m"
"$LOGOS" -c generator=internal "$SRC/Redesigned/Pages/AppLandscape.x" > "$OUT/AppLandscape.m"
"$LOGOS" -c generator=internal "$SRC/Redesigned/Player/PlayerTitle.x" > "$OUT/PlayerTitle.m"
"$LOGOS" -c generator=internal "$SRC/Shared/Player/PlayerVoiceViews.x" > "$OUT/PlayerVoiceViews.m"
sed '/^@interface SGRSkinWatcher/,$d' "$SRC/Redesigned/Theme/PlayerSkin.x" > "$OUT/skin-placement.inc"
sed -n '/^id SGPlayerAdvanceRepeat(/,/^}/p' "$SRC/Shared/Player/PlayerState.x" > "$OUT/repeat.inc"
sed -n '/^BOOL SGRPlayerCanRepeat(/,/^}/p' "$SRC/Redesigned/Player/PlayerQueuePage.inc" >> "$OUT/repeat.inc"
sed -n '/^static NSHashTable \*sgr_holders;/,/^static BOOL sgr_wasOff;/p; /^void SGRLyricsHoldAwake(/,/^}/p' \
    "$SRC/Redesigned/Lyrics/LyricsTools.m" > "$OUT/awake.inc"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -DSG_CLOVER=1 -g -O0 -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -I"$SRC/Redesigned/Player" -I"$SRC/Redesigned/Theme" -I"$HERE" -I"$OUT" -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations \
    "$SRC/Core/SGVisualMode.m" "$SRC/Redesigned/Kit/SGRModeCover.m" "$SRC/Redesigned/Kit/SGRModeThumb.m" \
    "$OUT/PlayerLandscape.m" "$SRC/Redesigned/Player/PlayerCoverCD.m" "$OUT/PlayerTitle.m" "$HERE/title-notification-check.m" "$HERE/title-notification-stubs.m" \
    -I"$SRC/Shared/Player" "$OUT/PlayerVoiceViews.m" "$SRC/Shared/Player/PlayerVoice.m" -framework MediaPlayer \
    "$SRC/Diagnostics/SGPlayerLayout.m" "$SRC/Core/SGDataRoot.m" \
    "$HERE/../shared/settings-bars.m" \
    "$SRC/Redesigned/Player/PlayerLandscapeCover.m" "$SRC/Redesigned/Player/PlayerScrubber.m" \
    "$SRC/Redesigned/Player/PlayerChorus.m" "$SRC/Redesigned/Player/PlayerDeviceName.m" \
    "$SRC/Core/SGAppMark.m" \
    "$SRC/Redesigned/Player/SGRLyricLine.m" "$SRC/Redesigned/Player/LyricLineTiming.m" \
    "$SRC/Shared/Lyrics/KaraokeTiming.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    "$HERE/skin-check.m" "$SRC/Redesigned/Theme/SkinArt.m" "$SRC/Redesigned/Theme/SkinRetro.m" "$SRC/Redesigned/Theme/SkinVis.m" \
    "$SRC/Redesigned/Theme/SkinView.m" "$SRC/Redesigned/Theme/SkinControls.m" \
    "$SRC/Redesigned/Theme/SkinTextures.m" "$SRC/Redesigned/Theme/SkinPrint.m" "$SRC/Redesigned/Theme/SkinRecord.m" \
    "$SRC/Redesigned/Theme/SkinHandheld.m" "$SRC/Redesigned/Theme/SkinWater.m" \
    "$SRC/Redesigned/Theme/SkinAmp.m" "$SRC/Redesigned/Theme/SkinMedia9.m" "$SRC/Redesigned/Theme/SkinMedia11.m" \
    "$SRC/Shared/Player/AudioQualityRules.m" -framework Metal \
    "$SRC/Redesigned/Kit/SGRGlyph.m" "$SRC/Redesigned/Kit/SGROrientation.m" "$OUT/AppLandscape.m" -framework AVFoundation -framework Symbols \
    "$HERE/landscape-lifecycle.m" "$SRC/Settings/SGMarquee.m" "$SRC/Redesigned/Kit/SGRTokens.m" "$SRC/Settings/SGPageStyle.m" "$SRC/Core/SGBackdropLuma.m" "$SRC/Core/SGViewTree.m" "$SRC/Core/SGLocalize.m" \
    "$SRC/Core/SGLog.m" "$HERE/../no-restart.m" -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    "$HERE/../catalyst-start.c" -Wl,-dead_strip -o "$APP/Contents/MacOS/Check"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.player.titlecheck</string>
<key>CFBundleVersion</key><string>1</string>
<key>UIApplicationSceneManifest</key><dict>
<key>UIApplicationSupportsMultipleScenes</key><false/>
<key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneConfigurationName</key><string>Default</string>
<key>UISceneDelegateClassName</key><string>SGTitleCheckScene</string>
</dict></array>
</dict></dict>
</dict></plist>
PLIST
codesign -f -s - "$APP" >/dev/null 2>&1
sh "$HERE/../launch-catalyst.sh" "$APP" 'landscape title notifications: \([1-9][0-9]*\)/\1 passed'
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS iPhone balanced orientation and foreground reconciliation' --env LANDSCAPE_DEVICE=phone
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS app and player share orientation and restore the page' --env LANDSCAPE_DEVICE=both
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS iPad split lyrics without acquiring rotation' --env LANDSCAPE_DEVICE=pad
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS style scrubbing and cover ownership' --env CHECK_SKINS=1
