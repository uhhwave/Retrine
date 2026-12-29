#!/bin/sh
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC="$ROOT/tweak/Sources"
if [ "${1:-}" = --catalyst ]; then
  SDK=$(xcrun --sdk macosx --show-sdk-path)
  target=macabi
  APP="${OUT:-$ROOT/harness/wireguard/build}/WGSettingsHost.app"
  contents="$APP/Contents"
  binary="$contents/MacOS/WGSettings"
  set -- -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" "$ROOT/harness/catalyst-start.c"
else
  SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
  target=simulator
  APP="${OUT:-$ROOT/harness/wireguard/build}/WGSettings.app"
  contents="$APP"
  binary="$APP/WGSettings"
  set --
fi
mkdir -p "$(dirname "$binary")"
xcrun clang -target $(uname -m)-apple-ios17.0-$target "$@" -isysroot "$SDK" -fobjc-arc -I"$SRC" \
  -Wall -Werror -Wno-deprecated-declarations \
  "$ROOT/harness/wireguard/settings.m" "$ROOT/harness/scene.m" \
  "$SRC/Shared/WireGuard/SGWGSettingsController.m" "$SRC/Core/SGLocalize.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLog.m" "$SRC/Core/SGUIMode.m" "$SRC/Settings/SGPage.m" "$SRC/../../harness/shared/settings-bars.m" \
  -framework UIKit -framework UniformTypeIdentifiers -framework Foundation -o "$binary"
if [ "$target" = simulator ]; then
  cp -R "$ROOT/tweak/layout/Library/Application Support/Retrine.bundle" "$APP/"
fi
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>WGSettings</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.wgsettings</string>
<key>CFBundleName</key><string>WireGuard Settings</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UILaunchScreen</key><dict/>
<key>UIUserInterfaceStyle</key><string>Dark</string>
<key>UIApplicationSceneManifest</key><dict>
<key>UISceneConfigurations</key><dict><key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneConfigurationName</key><string>Default</string>
<key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
</dict></array></dict></dict>
</dict></plist>
PLIST
if [ "$target" = macabi ]; then
  codesign -f -s - "$APP"
  exec sh "$ROOT/harness/launch-catalyst.sh" "$APP" 'PASS WireGuard restart count' --args restart-check
fi
echo "$APP"
