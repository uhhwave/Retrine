#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Playlist/PlaylistChips.x" > "$OUT/chips.m"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Playlist/PlaylistSortChip.x" > "$OUT/sort.m"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Playlist/PlaylistChipsGlass.x" > "$OUT/glass.m"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Playlist/PlaylistRecommendations.x" > "$OUT/recommendations.m"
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
HARNESS_BUILD_DIR="$OUT/detail" sh "$HERE/rows-check.sh" chips
for legacy in 0 1; do
    xcrun clang -DLEGACY_LIST=$legacy @"$OUT/detail/chips.rsp" \
        "$HERE/../catalyst-start.c" "$HERE/../scene.m" "$HERE/chip-check.m" \
        "$OUT/chips.m" "$OUT/sort.m" "$OUT/glass.m" "$OUT/recommendations.m" "$OUT/sections.o" \
        -L"$SDK/usr/lib/swift" -L"$SDK/System/iOSSupport/usr/lib/swift" \
        -o "$APP/Contents/MacOS/playlist-chip"
    codesign -f -s - "$APP" >/dev/null 2>&1
    for redesign in NO YES; do
        CFFIXED_USER_HOME="$OUT" sh "$HERE/../launch-catalyst.sh" "$APP" 'Playlist chip row: passed' \
            --args -harness.below26 YES -spotifyglass.redesign.untested YES -spotifyglass.redesign "$redesign"
    done
    CFFIXED_USER_HOME="$OUT" sh "$HERE/../launch-catalyst.sh" "$APP" 'Playlist tablet RTL: passed' \
        --args -spotifyglass.redesign YES -harness.tabletRTL YES -AppleTextDirection YES -NSForceRightToLeftWritingDirection YES
    if [ "$legacy" = 0 ]; then
        CFFIXED_USER_HOME="$OUT" sh "$HERE/../launch-catalyst.sh" "$APP" 'Playlist chip row: passed' \
            --args -spotifyglass.redesign YES -harness.glass YES
        CFFIXED_USER_HOME="$OUT" sh "$HERE/../launch-catalyst.sh" "$APP" 'Playlist chip row: passed' \
            --args -spotifyglass.redesign YES -harness.glass YES -spotifyglass.redesign.playlist.glassChips YES \
            -spotifyglass.redesign.playlist.hide.curation NO
        CFFIXED_USER_HOME="$OUT" sh "$HERE/../launch-catalyst.sh" "$APP" 'Playlist chip row: passed' \
            --args -spotifyglass.redesign YES -harness.glass YES -spotifyglass.redesign.playlist.glassChips YES
    fi
done
HARNESS_BUILD_DIR="$OUT/detail" sh "$HERE/rows-check.sh" catalyst
