#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/automix-ui.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
APP="$OUT/Check.app"
mkdir -p "$APP/Contents/MacOS"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/Player/AudioQuality.x" > "$OUT/quality.inc"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -Wno-deprecated-declarations \
    -I"$OUT" -I"$SRC" -I"$SRC/Shared/Player" "$HERE/ui-check.m" \
    "$SRC/Shared/Player/AudioQualityRules.m" "$SRC/Core/SGViewTree.m" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
    "$HERE/../catalyst-start.c" -o "$APP/Contents/MacOS/AutoMixUI"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AutoMixUI</string>
<key>CFBundleIdentifier</key><string>com.retrine.automix.uicheck</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" TransitionScene
codesign -f -s - "$APP" >/dev/null
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS: glow, RTL, Reduce Motion, visibility, scrubbing, quality swap and restoration'
