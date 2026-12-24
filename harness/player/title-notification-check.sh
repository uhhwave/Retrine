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
"$LOGOS" -c generator=internal "$SRC/Redesigned/Player/PlayerTitle.x" > "$OUT/PlayerTitle.m"
sed -n '/^id SGPlayerAdvanceRepeat(/,/^}/p' "$SRC/Shared/Player/PlayerState.x" > "$OUT/repeat.inc"
sed -n '/^BOOL SGRPlayerCanRepeat(/,/^}/p' "$SRC/Redesigned/Player/PlayerQueuePage.inc" >> "$OUT/repeat.inc"
sed -n '/^static NSHashTable \*sgr_holders;/,/^static BOOL sgr_wasOff;/p; /^void SGRLyricsHoldAwake(/,/^}/p' \
    "$SRC/Redesigned/Lyrics/LyricsTools.m" > "$OUT/awake.inc"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -g -O0 -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -I"$SRC/Redesigned/Player" -I"$HERE" -I"$OUT" -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations \
    "$OUT/PlayerLandscape.m" "$SRC/Redesigned/Player/PlayerCoverCD.m" "$OUT/PlayerTitle.m" "$HERE/title-notification-check.m" "$HERE/title-notification-stubs.m" \
    "$HERE/landscape-lifecycle.m" "$SRC/Settings/SGMarquee.m" "$SRC/Redesigned/Kit/SGRTokens.m" "$SRC/Settings/SGPageStyle.m" "$SRC/Core/SGViewTree.m" "$SRC/Core/SGLocalize.m" \
    "$HERE/../no-restart.m" -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    "$HERE/../catalyst-start.c" -o "$APP/Contents/MacOS/Check"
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
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS iPad does not acquire or present' --env LANDSCAPE_DEVICE=pad
