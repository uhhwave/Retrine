#!/bin/bash
# A header's group capsule and its menu (group-check.m) in a Mac Catalyst app of its own: the real Kit/SGRGlass.m. No
# simulator. The build goes to a temporary folder, removed on exit. Exits nonzero on a failure.
#     bash harness/system-menu/group-check.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-group-check.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
for hook in Redesigned/Kit/SGRAlertHook Redesigned/ContextMenu/SGRDropdownButtons Redesigned/Kit/SGRSettingsSwitches Redesigned/NowPlaying/QueueGlass; do
    "${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/$hook.x" > "$OUT/${hook##*/}.gen.m"
done
APP="$OUT/GroupCheck.app"
mkdir -p "$APP/Contents/MacOS"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>group-check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.system-menu.group-check</string>
<key>CFBundleVersion</key><string>1</string>
<key>UIApplicationSceneManifest</key><dict>
<key>UIApplicationSupportsMultipleScenes</key><false/>
<key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneConfigurationName</key><string>Default</string>
<key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
</dict></array></dict></dict>
</dict></plist>
PLIST
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -O0 -g -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -Wno-deprecated-declarations \
    -I"$SRC/Redesigned/Kit" -I"$SRC/Redesigned/ContextMenu" -Wl,-dead_strip \
    "$HERE/../catalyst-start.c" "$HERE/group-check.m" "$HERE/legacy-check.m" "$HERE/../scene.m" "$OUT"/*.gen.m \
    "$SRC/Redesigned/ContextMenu/SGRDropdownController.m" "$SRC/Redesigned/Kit/SGRAlertScreen.m" "$SRC/Redesigned/NowPlaying/DJQueueButton.m" \
    "${RESTYLE_SOURCE:-$SRC/Redesigned/Kit/SGRRestyle.m}" "$SRC/Redesigned/Kit/SGRRollingDigits.m" "$SRC/Redesigned/Kit/SGRRefinements.m" \
    "$SRC/Redesigned/Kit/SGRGlass.m" "$SRC/Redesigned/Kit/SGRTokens.m" "$SRC/Redesigned/Kit/SGRPalette.m" \
    "$SRC/Core/SGLog.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLocalize.m" "$SRC"/Core/SG*Glass*.m "$SRC/Core/SGViewTree.m" \
    "$SRC/Core/SGFlagForce.m" "$SRC/Settings/SGPageStyle.m" "$SRC/Core/SGBackdropLuma.m" "$SRC/Settings/SGPage.m" "$SRC/Settings/SGRestartBar.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework CoreImage -framework Foundation -framework CoreText \
    -o "$APP/Contents/MacOS/group-check"
codesign -f -s - "$APP" > /dev/null 2>&1
sh "$HERE/../launch-catalyst.sh" "$APP" '\[harness\] PASS header group' --args -spotifyglass.redesign.legacyglass YES
legacy() {
    sh "$HERE/../launch-catalyst.sh" "$APP" '\[harness\] PASS legacy dropdown, peer policy and alert' \
        --args -legacy-dropdown YES "$@" -AppleLanguages '(ko)'
}
legacy
legacy -spotifyglass.redesign.legacyglass YES
