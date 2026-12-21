#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${HARNESS_SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
APP="$OUT/LargeTitle.app"
mkdir -p "$APP/Contents/MacOS"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>large-title-check</string>
<key>CFBundleIdentifier</key><string>app.retrine.harness.large-title</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
for f in Kit/SGRScrolledTitle Album/AlbumField; do
    "${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/$f.x" > "$OUT/${f##*/}.m"
done
sed -n '/^UIView \*SGRPlaylistPageOf(/,/^}/p' "$SRC/Redesigned/Playlist/PlaylistHeader.x" > "$OUT/pages.inc"
sed -n '/^static NSString \*const kPageIdentifier =/p; /^UIView \*SGRArtistPageOf(/,/^}/p' "$SRC/Redesigned/Artist/ArtistField.x" >> "$OUT/pages.inc"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -Wno-deprecated-declarations \
    -I"$SRC" -I"$SRC/Redesigned/Kit" -I"$SRC/Redesigned/Album" -I"$OUT" \
    "$HERE/large-title-check.m" "$OUT/SGRScrolledTitle.m" "$OUT/AlbumField.m" \
    "$SRC/Core/SGViewTree.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLog.m" \
    -framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore \
    -o "$APP/Contents/MacOS/large-title-check"
codesign -f -s - "$APP"
"$APP/Contents/MacOS/large-title-check" -spotifyglass.redesign.pageTitleWhenScrolled YES
