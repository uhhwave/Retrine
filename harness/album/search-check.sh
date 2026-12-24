#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
APP="$OUT/AlbumSearch.app"
mkdir -p "$APP/Contents/MacOS"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/AlbumSearch/AlbumSearch.x" > "$OUT/AlbumSearch.inc"
sed '/^%hook/,$d' "$SRC/Shared/LikedSongs/LikedSelection.x" > "$OUT/LikedSelection.m"
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -Werror -Wno-deprecated-declarations \
    -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -I"$SRC/Shared/AlbumSearch" -I"$SRC/Shared/LikedSongs" -I"$OUT" -Wl,-dead_strip \
    "$HERE/../catalyst-start.c" "$HERE/search-check.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGViewTree.m" \
    "$SRC/Shared/LikedSongs/LikedSearch.m" "$SRC/Shared/LikedSongs/ArtistList.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    "$OUT/LikedSelection.m" "$SRC/Shared/LikedSongs/LikedMarks.m" "$SRC/Shared/SpotifyMetadata/SGSpotifyCounts.m" "$SRC/Core/SGDataRoot.m" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -o "$APP/Contents/MacOS/AlbumSearch"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AlbumSearch</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>app.retrine.harness.album-search</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" AlbumSearchScene
codesign -f -s - "$APP" >/dev/null
sh "$HERE/../launch-catalyst.sh" "$APP" \
    'Album track search: cover/row pulls, gentle/mid-list/shelf rejection, neutral tint under green appearance, placement under the top bar, scrolling and pinned search, native track options and unavailable row, 502 tracks, credits, Unicode, IME, no matches, floating Play pixels and hit testing, clear/cancel, toggle, single, unavailable player, in-album playback and teardown passed'
