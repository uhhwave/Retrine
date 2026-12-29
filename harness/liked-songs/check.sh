#!/bin/bash
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
TARGET="$(uname -m)-apple-ios17.0-macabi"
APP="$OUT/LikedSongs.app"
mkdir -p "$APP/Contents/MacOS"
CC=(xcrun clang -target "$TARGET" -fobjc-arc -Werror -Wno-deprecated-declarations -isysroot "$SDK"
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$SRC/Shared/LikedSongs")
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/LikedSongs/LikedSelection.x" > "$OUT/hook.m"
"${CC[@]}" -fsyntax-only "$OUT/hook.m"
"${CC[@]}" -c "$SRC/Shared/LikedSongs/ArtistList.m" -o "$OUT/ArtistList.o"
"${CC[@]}" -include "$HERE/PhoneBodyFont.h" -c "$SRC/Shared/LikedSongs/ArtistControls.m" -o "$OUT/ArtistControls.o"
"${CC[@]}" -c "$SRC/Shared/LikedSongs/LikedMarks.m" -o "$OUT/LikedMarks.o"
"${CC[@]}" -c "$SRC/Settings/SGPageStyle.m" -o "$OUT/SGPageStyle.o"
"${CC[@]}" -c "$SRC/Core/SGBackdropLuma.m" -o "$OUT/SGBackdropLuma.o"
"${CC[@]}" -c "$HERE/../shared/settings-bars.m" -o "$OUT/settings-bars.o"
"${CC[@]}" -c "$SRC/Redesigned/Kit/SGRAccentContext.m" -o "$OUT/SGRAccentContext.o"
sed '/^%hook/,$d' "$SRC/Shared/LikedSongs/LikedSelection.x" > "$OUT/LikedSelection.inc"
sed -n '/^@protocol SGCollectionPlatform/,/^@end/p; /^static __weak id sg_platform;/p; /^BOOL SGAddLikedTracks(/,/^}/p' \
    "$SRC/Shared/HeadGestures/HeadGestures.x" > "$OUT/BulkLike.inc"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/LikedSongs/ArtistTracks.x" |
    sed 's/^@interface SGLikedTracks : NSObject/@interface SGLikedTracks (Playback)/' > "$OUT/ArtistTracks.inc"
"${CC[@]}" -c "$SRC/Core/SGViewTree.m" -o "$OUT/SGViewTree.o"
"${CC[@]}" -c "$SRC/Shared/AdBlock/Protobuf.m" -o "$OUT/Protobuf.o"
"${CC[@]}" -c "$SRC/Shared/SpotifyMetadata/SGSpotifyCounts.m" -o "$OUT/SGSpotifyCounts.o"
"${CC[@]}" -c "$SRC/Core/SGDataRoot.m" -o "$OUT/SGDataRoot.o"
"${CC[@]}" -c "$SRC/Shared/LikedSongs/LikedSearch.m" -o "$OUT/LikedSearch.o"
"${CC[@]}" -c "$SRC/Shared/SongStats/Popular.m" -o "$OUT/Popular.o"
"${CC[@]}" -c "$SRC/Shared/SongStats/StreamLabel.m" -o "$OUT/StreamLabel.o"
"${CC[@]}" -c "$SRC/Shared/TrackColors/TrackInk.m" -o "$OUT/TrackInk.o"
"${CC[@]}" -c "$SRC/Redesigned/Theme/SGRThemeStore.m" -o "$OUT/SGRThemeStore.o"
"${CC[@]}" -I"$OUT" -c "$HERE/check.m" -o "$OUT/check.o"
"${CC[@]}" -c "$HERE/../catalyst-start.c" -o "$OUT/catalyst-start.o"
xcrun swiftc -target "$TARGET" -sdk "$SDK" -Fsystem "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -warnings-as-errors -parse-as-library -emit-object -module-name Search_FeatureImpl "$HERE/SearchFixture.swift" -o "$OUT/SearchFixture.o"
xcrun swiftc -target "$TARGET" -sdk "$SDK" -Fsystem "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -warnings-as-errors -parse-as-library -module-name CreatorPages_CreatorPageImpl "$SRC/Shared/AlbumQueue/AlbumPage.swift" \
    "$SRC/Shared/SongStats/SongRow.swift" "$HERE/SongFixture.swift" "$OUT/SearchFixture.o" "$OUT/Popular.o" "$OUT/StreamLabel.o" \
    "$SRC/Shared/LikedSongs/LikedTracks.swift" "$HERE/Fixture.swift" \
    "$OUT/ArtistList.o" "$OUT/ArtistControls.o" "$OUT/LikedMarks.o" "$OUT/SGPageStyle.o" "$OUT/SGBackdropLuma.o" "$OUT/settings-bars.o" "$OUT/SGRAccentContext.o" \
    "$OUT/LikedSearch.o" "$OUT/Protobuf.o" "$OUT/SGViewTree.o" "$OUT/SGRThemeStore.o" \
    "$OUT/SGSpotifyCounts.o" "$OUT/SGDataRoot.o" "$OUT/TrackInk.o" \
    "$OUT/check.o" "$OUT/catalyst-start.o" -Xlinker -dead_strip -framework UIKit -framework QuartzCore \
    -framework CoreGraphics -o "$APP/Contents/MacOS/LikedSongs"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>LikedSongs</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>app.retrine.harness.liked-songs</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" LikedScene
codesign -f -s - "$APP" >/dev/null
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS Artist unavailable' --env ARTIST_MISSING_TOKEN=1
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS Liked Songs'
