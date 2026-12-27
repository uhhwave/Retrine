#!/bin/bash
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-particles.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
APP="$OUT/Particles.app"
mkdir -p "$APP/Contents/MacOS" "$OUT/home"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Particles</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.particles-check</string>
<key>CFBundleVersion</key><string>1</string>
<key>UIApplicationSceneManifest</key><dict><key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneDelegateClassName</key><string>ParticleScene</string>
</dict></array></dict></dict></dict></plist>
PLIST
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/AppBackground/SGAppBackground.x" > "$OUT/SGAppBackground.m"
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" -fobjc-arc -O0 \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$SRC/Shared/AppBackground" \
    "$HERE/../catalyst-start.c" "$HERE/check.m" "$OUT/SGAppBackground.m" \
    "$SRC/Shared/AppBackground/SGAppBackgroundView.m" "$SRC/Shared/AppBackground/SGAppBackgroundStore.m" \
    "$SRC/Shared/AppBackground/SGAppBackgroundSettings.m" "$SRC/Shared/AppBackground/SGParticleSettings.m" \
    "$SRC/Shared/AppBackground/SGParticles.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGVisualMode.m" \
    "$SRC/Core/SGViewTree.m" "$SRC/Core/SGLog.m" "$SRC/Core/SGTopController.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework PhotosUI \
    -framework Foundation -o "$APP/Contents/MacOS/Particles"
codesign -f -s - "$APP"
export CFFIXED_USER_HOME="$OUT/home"
sh "$HERE/../launch-catalyst.sh" "$APP" 'particles: policy, presets, controls, live composition and lifecycle passed'
