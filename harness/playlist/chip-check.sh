#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
{
    printf '#import <UIKit/UIKit.h>\n#import <objc/runtime.h>\n#import "Core/SGViewTree.h"\n'
    printf '#import "Playlist.h"\n'
    awk '/^#pragma mark - Spotify.s chip row/ { chip=1 } chip; /^static void installChipRow/ { init=1 } init && /^}/ { exit }' "$SRC/Redesigned/Playlist/PlaylistRows.x"
    printf '%%ctor {\n    installChipRow();\n}\n'
} > "$OUT/chip.x"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$OUT/chip.x" > "$OUT/chip.m"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Playlist/PlaylistRecommendations.x" > "$OUT/recommendations.m"
sed '/^%ctor/,$d' "$SRC/Redesigned/Playlist/PlaylistChips.x" > "$OUT/toolbar.inc"
SDK=$(xcrun --sdk macosx --show-sdk-path)
TARGET="$(uname -m)-apple-ios17.0-macabi"
xcrun swiftc -target "$TARGET" -sdk "$SDK" -Fsystem "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -parse-as-library -whole-module-optimization -emit-object "$SRC/Redesigned/Playlist/PlaylistRecommendations.swift" \
    "$HERE/Recommendations.swift" -o "$OUT/sections.o"
APP="$OUT/PlaylistChip.app"
mkdir -p "$APP/Contents/MacOS"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>playlist-chip</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.playlist-chip</string>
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
for legacy in 0 1; do
    xcrun clang -DLEGACY_LIST=$legacy -target "$TARGET" -fobjc-arc -isysroot "$SDK" \
        -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$SRC/Redesigned/Playlist" -I"$OUT" \
        "$HERE/../catalyst-start.c" "$HERE/chip-check.m" "$HERE/../scene.m" "$OUT/chip.m" "$SRC/Core/SGViewTree.m" "$SRC/Core/SGPrefs.m" \
        "$OUT/recommendations.m" "$OUT/sections.o" -L"$SDK/usr/lib/swift" -L"$SDK/System/iOSSupport/usr/lib/swift" \
        -framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore -o "$APP/Contents/MacOS/playlist-chip"
    codesign -f -s - "$APP" >/dev/null 2>&1
    sh "$HERE/../launch-catalyst.sh" "$APP" 'Playlist chip row: passed'
done
HARNESS_BUILD_DIR="$OUT/detail" sh "$HERE/rows-check.sh" catalyst
