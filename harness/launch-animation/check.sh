#!/bin/bash
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-launch-animation.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
APP="$OUT/LaunchAnimation.app"
mkdir -p "$APP/Contents/MacOS" "$OUT/home"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>LaunchAnimation</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.launch-animation-check</string>
<key>CFBundleVersion</key><string>1</string>
<key>UIApplicationSceneManifest</key><dict><key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneDelegateClassName</key><string>LaunchAnimationScene</string>
</dict></array></dict></dict></dict></plist>
PLIST
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" -fobjc-arc -O0 \
    -Wall -Werror -Wno-deprecated-declarations \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$SRC/Shared/LaunchAnimation" \
    "$HERE/../catalyst-start.c" "$HERE/check.m" \
    "$SRC/Shared/LaunchAnimation/SGLaunchArtworkCache.m" \
    "$SRC/Shared/LaunchAnimation/SGLaunchAnimationOverlay.m" \
    "$SRC/Shared/LaunchAnimation/SGLaunchAnimationSettings.m" \
    "$SRC/Core/SGPrefs.m" "$SRC/Core/SGAccentWash.m" "$SRC/Core/SGTopController.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    -o "$APP/Contents/MacOS/LaunchAnimation"
codesign -f -s - "$APP"
export CFFIXED_USER_HOME="$OUT/home"
sh "$HERE/../launch-catalyst.sh" "$APP" 'launch-animation: prefs, shuffle, cache, 8 styles, reduce-motion and settings passed'
