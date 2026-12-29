#!/bin/sh
# Builds the Live Activity page harness for the simulator: Shared/LiveActivity's page and its preview, the
# Settings/ framework as they are in the tweak, stubs.m for the activity and the sleep timer.
set -e
SRC=$(cd "$(dirname "$0")/../../tweak/Sources" && pwd)
OUT=${OUT:-$(dirname "$0")/build}
rm -rf "$OUT"; mkdir -p "$OUT/LiveActivityPageHarness.app"

SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun -sdk iphonesimulator clang -target $(uname -m)-apple-ios17.0-simulator -fobjc-arc -g -O0 \
    -I"$SRC" -isysroot "$SDK" -Wall -Werror -Wno-deprecated-declarations \
    "$(dirname "$0")/main.m" "$(dirname "$0")/stubs.m" "$(dirname "$0")/../scene.m" \
    "$SRC"/Shared/LiveActivity/LiveActivitySettings.m "$SRC"/Shared/LiveActivity/SGLiveActivityPreview.m \
    "$SRC"/Settings/SGPage.m "$SRC/Settings/SGRestartBar.m" "$SRC"/Settings/SGPageStyle.m "$SRC"/Settings/SGModPage.m "$SRC/Settings/SGPictureCell.m" "$SRC"/Settings/SGSettingsSearch.m "$SRC"/Settings/SGSettingsIndex.m "$SRC"/Settings/SGGlowSwitch.m \
    "$SRC"/Core/SGLog.m "$SRC"/Core/SGPrefs.m "$SRC"/Core/SGLocalize.m "$SRC"/Core/SGGlass.m "$SRC"/Core/SGBackdropLuma.m "$SRC"/Core/SGViewTree.m "$SRC"/Core/SGFlagForce.m "$SRC"/Core/SGUIMode.m \
    "$SRC/Core/SGLegacyGlass.m" "$SRC/Core/SGGlassTouch.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    -o "$OUT/LiveActivityPageHarness.app/LiveActivityPageHarness"

cat > "$OUT/LiveActivityPageHarness.app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>LiveActivityPageHarness</string>
<key>CFBundleIdentifier</key><string>com.vojta.liveactivitypageharness</string>
<key>CFBundleName</key><string>LiveActivityPageHarness</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UIUserInterfaceStyle</key><string>Dark</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
  <key>UIApplicationSupportsMultipleScenes</key><false/>
  <key>UISceneConfigurations</key><dict>
    <key>UIWindowSceneSessionRoleApplication</key><array><dict>
      <key>UISceneConfigurationName</key><string>Default</string>
      <key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
    </dict></array>
  </dict>
</dict>
</dict></plist>
PLIST
echo "built $OUT/LiveActivityPageHarness.app"

SDK=$(xcrun --sdk macosx --show-sdk-path)
sed 's/^%ctor {/static void launchProducer(void) {/' "$SRC/Shared/LiveActivity/LiveActivity.x" > "$OUT/producer.inc"
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -Wall -Werror \
    -I"$SRC" -I"$SRC/Shared/LiveActivity" -I"$OUT" "$(dirname "$0")/producer.m" "$SRC/Shared/Player/PlayerVoice.m" \
    -framework UIKit -framework MediaPlayer -framework CoreGraphics -o "$OUT/producer"
"$OUT/producer"
