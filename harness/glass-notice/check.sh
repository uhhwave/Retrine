#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
APP=$OUT/Check.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp -R "$SRC/../layout/Library/Application Support/Retrine.bundle" "$APP/Contents/Resources/"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/AlbumQueue/AlbumQueueMenu.x" > "$OUT/AlbumQueueMenu.m"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Native/Album/Album.x" > "$OUT/Album.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -O0 -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$SRC/Shared/AlbumQueue" \
    -Wall -Werror -Wno-deprecated-declarations \
    -DUIAccessibilityIsReduceMotionEnabled=HarnessReduceMotion \
    -DUIAccessibilityIsReduceTransparencyEnabled=HarnessReduceTransparency \
    "$HERE/../catalyst-start.c" "$HERE/check.m" "$SRC/Shared/GlassNotice/SGGlassNotice.m" \
    "$OUT/AlbumQueueMenu.m" "$SRC/Shared/AlbumQueue/AlbumQueue.m" "$SRC/Shared/AlbumQueue/AlbumQueueContext.m" \
    -I"$SRC/Native/Album" "$OUT/Album.m" "$SRC/Native/Declutter/Declutter.m" "$SRC/Core/SGBackdrop.m" \
    "$SRC/Shared/ContextMenu/MenuLayout.m" "$SRC/Shared/ContextMenu/SGRContextMenuRows.m" "$SRC/Core/SGLog.m" \
    "$SRC/Core/SGLocalize.m" "$SRC/Core/SGViewTree.m" \
    "$SRC/Core/SGGlass.m" "$SRC/Core/SGGlassTouch.m" "$SRC/Core/SGLegacyGlass.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -framework Symbols \
    -o "$APP/Contents/MacOS/Check"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.glassnoticecheck</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" NoticeScene
codesign -f -s - "$APP" >/dev/null
sh "$HERE/../launch-catalyst.sh" "$APP" \
    'Glass notice: stock, errors, queue suppression, compact, swipe and duration passed' --args -spotifyglass.language 2
