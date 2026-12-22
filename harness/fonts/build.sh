#!/bin/sh
# build.sh: builds check.m with the real FontLibrary.m, the free fonts page, the Font page and the page framework as the
# tweak compiles them, as Mac Catalyst apps with separate homes under build/ (or BUILD_DIR).
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
SDK=$(xcrun --sdk macosx --show-sdk-path)
OUT=${BUILD_DIR:-"$HERE/build"}
mkdir -p "$OUT/home" "$OUT/FontsCheck.app/Contents/MacOS"
cat > "$OUT/FontsCheck.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>FontsCheck</string>
<key>CFBundleIdentifier</key><string>com.retrine.harness.fonts</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
xcrun -sdk macosx clang -target $(uname -m)-apple-ios17.0-macabi -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -g -Wall -Werror -Wno-deprecated-declarations -I"$SRC" "$HERE/check.m" "$HERE/../settings-search/search-attach-stub.m" \
    "$HERE/font-import-source.m" "$HERE/import-io.m" "$SRC"/Settings/SGModPage.m "$HERE/font-library-page-source.m" "$SRC"/Shared/Fonts/FontSelection.m "$SRC"/Core/SGFileHash.m "$SRC"/Shared/LyricsPiP/LyricsPiPStyle.m \
    "$SRC"/Shared/LyricsPiP/LyricsPiPSettings.m "$SRC"/Shared/LyricsPiP/LyricsPiPFrame.m \
    "$SRC"/Shared/LyricsBackground/LyricsBackground.m "$SRC"/Shared/LyricsBackground/LyricsBackgroundSettings.m \
    "$SRC"/Settings/SGPage.m "$SRC"/Settings/SGPageStyle.m "$SRC"/Settings/SGGlowSwitch.m \
    "$SRC"/Core/SGLog.m "$SRC"/Core/SGPrefs.m "$SRC"/Core/SGLocalize.m "$SRC"/Core/SGGlass.m "$SRC"/Core/SGViewTree.m "$SRC"/Core/SGFlagForce.m "$SRC"/Core/SGUIMode.m \
    "$SRC/Core/SGLegacyGlass.m" "$SRC/Core/SGGlassTouch.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -framework CoreText -framework ImageIO -framework UniformTypeIdentifiers -framework Accelerate \
    "$SRC/Core/SGDataRoot.m" -o "$OUT/FontsCheck.app/Contents/MacOS/FontsCheck"
codesign -f -s - "$OUT/FontsCheck.app"
CFFIXED_USER_HOME="$OUT/home" "$OUT/FontsCheck.app/Contents/MacOS/FontsCheck"
mkdir -p "$OUT/selection-home" "$OUT/FontsSelection.app/Contents/MacOS"
cat > "$OUT/FontsSelection.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>FontsSelection</string>
<key>CFBundleIdentifier</key><string>com.retrine.harness.fonts.selection</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
xcrun -sdk macosx clang -target $(uname -m)-apple-ios17.0-macabi -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -g -Wall -Werror -Wno-deprecated-declarations -I"$SRC" \
    "$HERE/selection-main.m" "$HERE/font-selection.m" "$HERE/import-io.m" "$HERE/font-library-source.m" "$HERE/../settings-search/search-attach-stub.m" \
    "$SRC"/Shared/Fonts/FontImport.m "$SRC"/Shared/Fonts/FontLibraryPage.m "$SRC"/Shared/Fonts/FontSelection.m "$SRC"/Core/SGFileHash.m \
    "$SRC"/Settings/SGPage.m "$SRC"/Settings/SGPageStyle.m "$SRC"/Settings/SGModPage.m "$SRC"/Settings/SGGlowSwitch.m \
    "$SRC"/Core/SGLog.m "$SRC"/Core/SGPrefs.m "$SRC"/Core/SGLocalize.m "$SRC"/Core/SGGlass.m "$SRC"/Core/SGViewTree.m "$SRC"/Core/SGFlagForce.m "$SRC"/Core/SGUIMode.m \
    "$SRC/Core/SGLegacyGlass.m" "$SRC/Core/SGGlassTouch.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -framework CoreText -framework UniformTypeIdentifiers \
    "$SRC/Core/SGDataRoot.m" -o "$OUT/FontsSelection.app/Contents/MacOS/FontsSelection"
codesign -f -s - "$OUT/FontsSelection.app"
SPACE_MONO="$SRC/../CloverShaders/Fonts/space-mono" CFFIXED_USER_HOME="$OUT/selection-home" "$OUT/FontsSelection.app/Contents/MacOS/FontsSelection"

mkdir -p "$OUT/hooks-home" "$OUT/FontsHooks.app/Contents/MacOS"
cat > "$OUT/FontsHooks.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>FontsHooks</string>
<key>CFBundleIdentifier</key><string>com.retrine.harness.fonts.hooks</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
# Compile the two Spotify request hooks as IMPs, omitting the separate system design hooks.
sed -e '/^%group Designs/,/^%end/d' -e '/^%hook UIFont/d' -e '/^%end/d' \
    -e 's/^+ (UIFont \*)fontWithName:.*/static UIFont *byName(id cls, SEL cmd, NSString *name, CGFloat size) {/' \
    -e 's/^+ (UIFont \*)fontWithDescriptor:.*/static UIFont *byDescriptor(id cls, SEL cmd, UIFontDescriptor *descriptor, CGFloat size) {/' \
    -e '/^static UIFont \*byName(/,/^}/s/%orig/originalName(cls, cmd, name, size)/g' \
    -e '/^static UIFont \*byDescriptor(/,/^}/s/%orig/fixture(cls, cmd, descriptor, size)/g' \
    -e 's/^%ctor {/static void launch(void) {/' -e 's/%init;/installHooks();/' -e '/%init(Designs)/d' \
    "$SRC/Shared/Fonts/Fonts.x" > "$OUT/Fonts.inc"
xcrun -sdk macosx clang -target $(uname -m)-apple-ios17.0-macabi -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -g -Wall -Werror -Wno-deprecated-declarations -I"$SRC" -I"$OUT" "$HERE/hooks.m" \
    -framework UIKit -framework Foundation -framework CoreText -o "$OUT/FontsHooks.app/Contents/MacOS/FontsHooks"
codesign -f -s - "$OUT/FontsHooks.app"
for family in "Circular Std" CircularSp CircularSp-Bold "CircularSp UI"; do
    IMPORT_FAMILY="$family" CFFIXED_USER_HOME="$OUT/hooks-home" "$OUT/FontsHooks.app/Contents/MacOS/FontsHooks"
done
