#!/bin/bash
set -eu
cd "$(dirname "$0")"
SRC=$(cd ../../tweak/Sources && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/artist-profile.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
TARGET="$(uname -m)-apple-ios17.0-macabi"
APP="$OUT/ArtistProfile.app"
mkdir -p "$APP/Contents/MacOS"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.retrine.artist-profile.check</string>
<key>CFBundleExecutable</key><string>artist-profile-check</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
sh ../catalyst-scene.sh "$APP" ProfileScene
LOGOS=${THEOS:-$HOME/theos}/bin/logos.pl
"$LOGOS" -c generator=internal "$SRC/Shared/Account/SGAccountScope.x" > "$OUT/SGAccountScope.m"
"$LOGOS" -c generator=internal "$SRC/Native/Artist/Artist.x" > "$OUT/Artist.m"
"$LOGOS" -c generator=internal "$SRC/Native/Declutter/CellSizing.x" > "$OUT/CellSizing.m"
"$LOGOS" -c generator=internal "$SRC/Shared/ArtistProfile/SGArtistFollow.x" > "$OUT/SGArtistFollow.m"
"$LOGOS" -c generator=internal "$SRC/Shared/ArtistProfile/SGArtistStats.x" > "$OUT/SGArtistStats.m"
"$LOGOS" -c generator=internal "$SRC/Shared/AnimatedArtwork/SGListCoverHook.x" > "$OUT/list.m"
xcrun swiftc -target "$TARGET" -sdk "$SDK" -F "$SDK/System/iOSSupport/System/Library/Frameworks" -parse-as-library -emit-object -wmo -module-name ProfileHeader \
    "$SRC/Shared/AlbumQueue/AlbumPage.swift" "$SRC/Shared/ArtistProfile/SGArtistIdentity.swift" Header.swift -o "$OUT/header.o"
xcrun clang -target "$TARGET" -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -fobjc-arc -Dfsync=profileSync -Wno-deprecated-declarations -I"$SRC" -I"$SRC/Shared/Account" -I"$SRC/Shared/AnimatedArtwork" -I"$SRC/Native/Artist" -I"$OUT" \
    -L"$(dirname "$(xcrun --find swiftc)")/../lib/swift/maccatalyst" -L"$SDK/usr/lib/swift" \
    ../catalyst-start.c -framework UIKit -framework QuartzCore -framework Foundation -framework CoreGraphics -framework AVFoundation \
    -framework CoreImage -framework CoreVideo -framework CoreMedia -framework ImageIO -framework UniformTypeIdentifiers -framework PhotosUI \
    main.m auth.m native.m movie.m "$OUT/header.o" "$OUT/SGArtistFollow.m" "$OUT/SGAccountScope.m" "$SRC/Core/SGLog.m" "$SRC/Core/SGImageContext.m" "$SRC/Core/SGViewTree.m" \
    "$SRC/Shared/ArtistProfile/SGArtistIdentity.m" "$SRC/Shared/ArtistProfile/SGArtistProfileStore.m" \
    playback.m "$SRC/Shared/ArtistProfile/SGArtistProfileMenu.m" avatars.m "$OUT/list.m" "$OUT/SGArtistStats.m" "$SRC/Shared/ArtistProfile/SGArtistAvatar.m" \
    "$SRC/Shared/AnimatedArtwork/SGCoverMedia.m" "$SRC/Native/Declutter/Declutter.m" "$OUT/CellSizing.m" \
    "$SRC/Redesigned/Artist/ArtistArtwork.m" "$SRC/Redesigned/Kit/SGRHeaderClip.m" \
    "$SRC/Shared/AnimatedArtwork/SGMotionClip.m" "$SRC/Shared/AdBlock/Protobuf.m" -Wl,-dead_strip -o "$APP/Contents/MacOS/artist-profile-check"
codesign -f -s - "$APP"
sh ../launch-catalyst.sh "$APP" \
    'PASS artist profiles: account hooks, identity, storage, still/video, leases, native fade and redesigned precedence' --args "$OUT"
