#!/bin/sh
# A podcast's speed button kept on one line inside the button, where it is tapped and framed for VoiceOver, the
# complete PlayerSpeedLabel.m, on Mac Catalyst; no simulator.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d /tmp/player-speed-label-check.XXXXXX)
trap 'rm -rf "$OUT"' EXIT
APP=$OUT/Check.app
mkdir -p "$APP/Contents/MacOS"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -g -O0 -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -I"$SRC/Redesigned/Player" -I"$HERE" -Wall -Wno-unused-parameter -Wno-deprecated-declarations \
    "$SRC/Redesigned/Player/PlayerSpeedLabel.m" "$HERE/speed-label-check.m" "$SRC/Redesigned/Kit/SGRRestyle.m" "$SRC/Redesigned/Kit/SGRRollingDigits.m" "$SRC/Redesigned/Kit/SGRTokens.m" \
    "$SRC/Core/SGViewTree.m" "$SRC/Core/SGLog.m" "$SRC/Settings/SGPageStyle.m" "$SRC/Core/SGBackdropLuma.m" "$SRC/../../harness/shared/settings-bars.m" "$SRC/Core/SGLocalize.m" "$SRC/Redesigned/Kit/SGRRefinements.m" \
    "$HERE/../no-restart.m" -framework UIKit -framework QuartzCore -framework CoreGraphics -framework CoreText -framework Foundation \
    "$HERE/../scene.m" "$HERE/../catalyst-start.c" -Wl,-dead_strip -o "$APP/Contents/MacOS/Check"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.player.speedlabelcheck</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" SGRHarnessScene
codesign -f -s - "$APP" >/dev/null 2>&1
sh "$HERE/../launch-catalyst.sh" "$APP" 'speed label checks: \([1-9][0-9]*\) of \1 right -- PASS'
