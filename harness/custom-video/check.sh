#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-custom-video.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
APP=$OUT/Check.app
mkdir -p "$APP/Contents/MacOS"
export CFFIXED_USER_HOME="$OUT"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/Player/VideoPiP.x" > "$OUT/VideoPiP.m"
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -I"$SRC/Shared/Player" "$OUT/VideoPiP.m" "$SRC/Core/SGPrefs.m" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -fobjc-arc -Wall -DSG_DRIVER=1 \
    "$HERE/check.m" "$SRC/Native/Player/FrontCover.m" "$SRC/Shared/CustomVideo/CustomVideoStore.m" "$SRC/Shared/CustomVideo/CustomVideoPlayback.m" \
    "$SRC/Shared/CustomVideo/CustomVideo.m" "$SRC/Shared/CustomVideo/CustomVideoPiP.m" -framework AVKit \
    "$SRC/Core/SGLocalize.m" "$SRC/Core/SGViewTree.m" "$SRC/Core/SGLog.m" -framework PhotosUI -framework QuartzCore \
    "$SRC/Shared/LocalFiles/LocalFiles.m" "$SRC/Shared/AnimatedArtwork/SGCoverMedia.m" \
    -framework Foundation -framework UIKit -framework CoreGraphics -framework ImageIO -framework UniformTypeIdentifiers \
    "$HERE/../catalyst-start.c" -framework AVFoundation -framework CoreMedia -framework CoreVideo -o "$APP/Contents/MacOS/Check"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.customvideo.check</string>
<key>CFBundleVersion</key><string>1</string>
<key>UIApplicationSceneManifest</key><dict>
<key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneConfigurationName</key><string>Default</string>
<key>UISceneDelegateClassName</key><string>VideoScene</string>
</dict></array>
</dict></dict>
</dict></plist>
PLIST
codesign -f -s - "$APP" >/dev/null
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS custom video' --args "$OUT"
