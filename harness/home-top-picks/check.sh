#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/home-top-picks.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
APP="$OUT/TopPicks.app"
mkdir -p "$APP/Contents/MacOS"
sed -n -e '/^#import /p' -e '/^static const CGFloat kFooter/p' \
    -e '/^static __weak UICollectionView \*sg_largeShelf;/p' \
    -e '/^static char kPartsKey,/,/^%ctor /{ /^%ctor /!p; }' \
    "$SRC/Redesigned/Home/HomeTopPicks.x" > "$OUT/cards.inc"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" -fobjc-arc -Wall -Werror \
    -Wno-deprecated-declarations -Wno-unused-function -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -I"$SRC/Redesigned/Home" -I"$OUT" "$HERE/../catalyst-start.c" "$HERE/check.m" \
    "$SRC/Redesigned/Home/HomeShelves.m" "$SRC/Redesigned/Kit/SGRPagePreview.m" \
    "$SRC/Redesigned/Kit/SGRTokens.m" "$SRC/Redesigned/Kit/SGRPalette.m" "$SRC/Redesigned/Kit/SGRRestyle.m" \
    "$SRC/Redesigned/Kit/SGRMiniatures.m" "$SRC/Redesigned/Kit/SGRModeCover.m" \
    "$SRC/Redesigned/Home/HomeCinema.m" \
    "$SRC/Settings/SGPage.m" "$SRC/Settings/SGRestartBar.m" "$SRC/Settings/SGPageStyle.m" "$SRC/Core/SGBackdropLuma.m" \
    "$SRC/Settings/SGModPage.m" "$SRC/Settings/SGPictureCell.m" "$SRC/Settings/SGSettingsSearch.m" \
    "$SRC/Settings/SGSettingsIndex.m" "$SRC/Settings/SGGlowSwitch.m" "$SRC/Settings/SGSourcesPage.m" \
    "$SRC/Core/SGLog.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLocalize.m" "$SRC/Core/SGGlass.m" \
    "$SRC/Core/SGViewTree.m" "$SRC/Core/SGLegacyGlass.m" "$SRC/Core/SGGlassTouch.m" \
    "$SRC/Core/SGFlagForce.m" "$SRC/Core/SGUIMode.m" "$SRC/Core/SGVisualMode.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework CoreImage -framework Foundation -framework CoreText \
    -o "$APP/Contents/MacOS/TopPicks"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>TopPicks</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.home.top-picks</string>
<key>CFBundleVersion</key><string>1</string>
<key>UIApplicationSceneManifest</key><dict><key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneDelegateClassName</key><string>TopPicksScene</string>
</dict></array></dict></dict>
</dict></plist>
PLIST
codesign -f -s - "$APP"
for style in 1 2 3 4 5; do
    sh "$HERE/../launch-catalyst.sh" "$APP" "PASS Top picks $style" --args \
        -harness.style "$style" -AppleLanguages '(en)' -AppleLocale en_US
done
