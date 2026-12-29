#!/bin/sh
# The Saved in sheet (Redesigned/Pages/SavedInSheet.m through SaveFolderGlass.x's passes, with SGRPlainCheck.x for
# selection indicators) as a Mac Catalyst app; no simulator. Both .x files go through Logos. Needs Theos ($THEOS, else
# ~/theos). Runs across iOS 26+ (`modern`) and `< iOS 26` (`legacy`) on default Saved mark, plus explicit PlainCheck,
# Dot, Heart and Star Saved marks. The build goes to a temporary folder (or OUT) and is removed on exit unless OUT is given.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
LOGOS=${THEOS:-$HOME/theos}/bin/logos.pl
if [ -n "${OUT:-}" ]; then mkdir -p "$OUT"; else OUT=$(mktemp -d /tmp/saved-in-sheet.XXXXXX); trap 'rm -rf "$OUT"' EXIT; fi
APP=$OUT/SavedInSheetCheck.app
mkdir -p "$APP/Contents/MacOS"
"$LOGOS" -c generator=internal "$SRC/Redesigned/Pages/SaveFolderGlass.x" > "$OUT/SaveFolderGlass.m"
"$LOGOS" -c generator=internal "$SRC/Redesigned/Kit/SGRPlainCheck.x" > "$OUT/SGRPlainCheck.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -g -O0 -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -I"$SRC/Redesigned/Pages" -I"$SRC/Redesigned/Kit" -Wall -Werror -Wno-unused-parameter -Wno-deprecated-declarations \
    "$HERE/../catalyst-start.c" "$OUT/SaveFolderGlass.m" "$OUT/SGRPlainCheck.m" "$HERE/check.m" "$HERE/../scene.m" \
    "$SRC/Redesigned/Pages/SavedInSheet.m" "$SRC/Redesigned/Kit/SGRRefinements.m" \
    "$SRC/Redesigned/Kit/SGRPass.m" "$SRC/Redesigned/Kit/SGRRestyle.m" \
    "$SRC/Core/SGLog.m" "$SRC/Core/SGViewTree.m" "$SRC/Core/SGPrefs.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework CoreText -framework Foundation -framework Symbols \
    -Wl,-export_dynamic -o "$APP/Contents/MacOS/saved-in-sheet-check"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>saved-in-sheet-check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.savedinsheet.check</string>
<key>CFBundleVersion</key><string>1</string>
<key>UIApplicationSceneManifest</key><dict>
<key>UIApplicationSupportsMultipleScenes</key><false/>
<key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneConfigurationName</key><string>Default</string>
<key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
</dict></array>
</dict></dict>
</dict></plist>
PLIST
codesign -f -s - "$APP" >/dev/null 2>&1
check() {
    label=$1
    shift
    sh "$HERE/../launch-catalyst.sh" "$APP" "\[harness\] saved-in-sheet $label: [1-9][0-9]* checks passed" --args "$@"
}
check modern -harness.mode modern -harness.mark default
check legacy -harness.mode legacy -harness.mark default
check plain -harness.mode modern -harness.mark plain -spotifyglass.redesign.savedMark 1
check dot -harness.mode modern -harness.mark dot -spotifyglass.redesign.savedMark 2
check heart -harness.mode modern -harness.mark heart -spotifyglass.redesign.savedMark 3
check star -harness.mode modern -harness.mark star -spotifyglass.redesign.savedMark 4
