#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
BUILD=$(mktemp -d "${TMPDIR:-/tmp}/retrine-report.XXXXXX")
trap 'rm -rf "$BUILD"' EXIT
APP="$BUILD/Report.app"
export CFFIXED_USER_HOME="$BUILD/home"
export TMPDIR="$BUILD/tmp"
mkdir -p "$APP/Contents/MacOS" "$CFFIXED_USER_HOME/Library/Preferences" "$TMPDIR"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -O1 -Wall -Wextra -Werror \
    -Wno-unused-parameter -Wno-deprecated-declarations -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -DSG_VERSION=\"test\" \
    "$HERE/../catalyst-start.c" "$HERE/check.m" "$SRC/App/About/SGBugTrimPage.m" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
    -framework ReplayKit -framework AVFoundation -framework CoreMedia -framework CoreVideo \
    -o "$APP/Contents/MacOS/Report"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Report</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.report-check</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
<key>UIApplicationSceneManifest</key><dict><key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneDelegateClassName</key><string>ReportScene</string>
</dict></array></dict></dict>
</dict></plist>
PLIST
codesign -f -s - "$APP"
sh "$HERE/../launch-catalyst.sh" "$APP" 'report: ok'
