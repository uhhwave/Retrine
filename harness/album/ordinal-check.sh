#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/album-ordinal.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
APP="$OUT/AlbumOrdinal.app"
mkdir -p "$APP/Contents/MacOS"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Album/AlbumRows.x" > "$OUT/AlbumRows.m"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Kit/SGRPageLayout.x" > "$OUT/SGRPageLayout.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -g -O0 -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -I"$SRC/Redesigned/Album" -Wall -Wno-unused-parameter -Wno-deprecated-declarations \
    -I"$SRC/Redesigned/Kit" "$OUT/SGRPageLayout.m" "$SRC/Redesigned/Kit/SGRStretchHero.m" "$SRC/Redesigned/Kit/SGRHeroVeil.m" \
    "$HERE/../catalyst-start.c" "$OUT/AlbumRows.m" "$HERE/ordinal-check.m" "$HERE/../shared/bars-player.m" \
    "$SRC/Core/SGLog.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGViewTree.m" "$SRC/Core/SGLocalize.m" \
    "$SRC/Redesigned/Kit/SGRPlayingBarsView.m" "$SRC/Redesigned/Kit/SGRRestyle.m" \
    "$SRC/Redesigned/Album/AlbumCredits.m" "$SRC/Redesigned/Album/AlbumSpotifyCounts.m" \
    "$SRC/Redesigned/Album/AlbumPlaysPlace.m" "$SRC/Redesigned/Album/AlbumPlaysText.m" \
    "$SRC/Shared/AdBlock/Protobuf.m" "$SRC/Shared/SpotifyMetadata/SGSpotifyCounts.m" \
    -Wl,-dead_strip -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    -o "$APP/Contents/MacOS/ordinal-check"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ordinal-check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>app.retrine.harness.album-ordinal</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" OrdinalScene
codesign -f -s - "$APP"
check() {
    sh "$HERE/../launch-catalyst.sh" "$APP" \
        'PASS ordinal geometry, credits, compact fit, badge, playback, count, RTL, resize and reuse' \
        --env "ORDINAL_CACHE=$OUT" --args \
        -spotifyglass.redesign.album.hide.trackArtists YES -spotifyglass.redesign.album.playCounts.place 1 \
        -spotifyglass.redesign.album.playCounts.source 0 -spotifyglass.redesign.album.trackNumbers "$1" \
        -spotifyglass.redesign.playingBars "$2" -AppleLanguages '(en)' -AppleLocale en_US
}
sh "$HERE/../launch-catalyst.sh" "$APP" 'PASS intrinsic album wrapping and late counts' \
    --env "ORDINAL_CACHE=$OUT" --args \
    -spotifyglass.redesign.album.playCounts.place 1 -spotifyglass.redesign.album.playCounts.source 1 \
    -spotifyglass.redesign.album.trackNumbers NO -spotifyglass.redesign.album.hide.trackArtists NO \
    -spotifyglass.redesign.playingBars NO -AppleLanguages '(en)' -AppleLocale en_US
check YES NO
check YES YES
check NO NO
