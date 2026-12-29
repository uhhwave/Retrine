#!/bin/sh
# The index and the live settings search field on Mac Catalyst.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=${HARNESS_BUILD_DIR:-"$HERE/build"}
APP="$OUT/SettingsSearch.app"
mkdir -p "$APP/Contents/MacOS" "$OUT/tmp"
# The index writes the recents under the app's own defaults domain; a throwaway home keeps the real one untouched.
export CFFIXED_USER_HOME="$OUT/tmp"
export TMPDIR="$OUT/tmp"
mkdir -p "$CFFIXED_USER_HOME/Library/Preferences"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -O1 -g -Wall -Wextra -Werror -Wno-unused-parameter \
    -Wno-deprecated-declarations -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I "$SRC" "$HERE/../catalyst-start.c" \
    "$HERE/check.m" "$SRC/Core/SGCounterStore.m" "$SRC/Settings/SGSettingsIndex.m" "$SRC/Settings/SGModPage.m" "$SRC/Settings/SGPictureCell.m" "$SRC/Settings/SGPage.m" "$SRC/Settings/SGRestartBar.m" \
    "$SRC/Settings/SGPageStyle.m" "$SRC/Settings/SGGlowSwitch.m" "$SRC/Core/SGLocalize.m" "$SRC/Core/SGPrefs.m" \
    "$SRC/Core/SGLog.m" "$SRC/Core/SGFlagForce.m" "$SRC/Core/SGUIMode.m" "$SRC/Core/SGViewTree.m" "$SRC"/Core/SG*Glass*.m "$SRC/Core/SGBackdropLuma.m" \
    "$SRC/Settings/SGSettingsSearch.m" "$SRC/Shared/Player/PlayerSettings.m" "$SRC/Redesigned/NowPlayingBar/NowPlayingBarSettings.m" -Wl,-dead_strip \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    -o "$APP/Contents/MacOS/settings-search"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>settings-search</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.settings-search-check</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
<key>UIApplicationSceneManifest</key><dict>
<key>UIApplicationSupportsMultipleScenes</key><false/>
<key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneDelegateClassName</key><string>SearchScene</string>
</dict></array></dict></dict>
</dict></plist>
PLIST
codesign -f -s - "$APP"
sh "$HERE/../launch-catalyst.sh" "$APP" 'settings search: \([1-9][0-9]*\)/\1 passed' --args -AppleLanguages '(en)'
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS settings search tint: spotifyglass\.accent, cached and active, preferences and theme, Clear' \
    --args -AppleLanguages '(en)' native
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS settings search tint: spotifyglass\.redesign\.accent, cached and active, preferences and theme, Clear' \
    --args -AppleLanguages '(en)' redesigned
