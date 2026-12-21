#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
APP="$OUT/QueueToast.app"
mkdir -p "$APP/Contents/MacOS"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/Player/QueueToast.x" > "$OUT/QueueToast.gen.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -Werror -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$SRC/Shared/Player" -I"$OUT" \
    "$HERE/../catalyst-start.c" "$HERE/check.m" -framework Foundation -framework UIKit -framework CoreGraphics -framework QuartzCore \
    -o "$APP/Contents/MacOS/QueueToast"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>QueueToast</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.queuetoastcheck</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" QueueToastScene
codesign -f -s - "$APP" >/dev/null
sh "$HERE/../launch-catalyst.sh" "$APP" \
    'Queue toast: direct and modal routes, pass-through on all sides, Open, swipe, persistent scale, duration and isolation passed'
