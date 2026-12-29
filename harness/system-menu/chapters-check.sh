#!/bin/sh
# Scenario 6: Podcast Chapters in Redesigned "..." menu (real PlayerMenu.m + MenuLayout.m + ContextMenu.x
# + FireControl.m + PlayerLyricLine.x + en/ko Localizable.strings on Mac Catalyst).
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
SRC=${SRC:-$ROOT/tweak/Sources}
LOGOS=${THEOS:-$HOME/theos}/bin/logos.pl
OUT=$(mktemp -d "${TMPDIR:-/tmp}/system-menu-chapters.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
APP=$OUT/Check.app
mkdir -p "$APP/Contents/MacOS"
cat > "$OUT/ContextMenu.m" <<'CLOCK'
#import <UIKit/UIKit.h>
void menuAfter(dispatch_time_t, dispatch_queue_t, dispatch_block_t);
#define dispatch_after menuAfter
CLOCK
"$LOGOS" -c generator=internal "${CONTEXT_MENU_SOURCE:-$SRC/Redesigned/ContextMenu/ContextMenu.x}" >> "$OUT/ContextMenu.m"
"$LOGOS" -c generator=internal "$SRC/Shared/ContextMenu/SheetMenu.x" > "$OUT/SheetMenu.m"
"$LOGOS" -c generator=internal "$SRC/Shared/Player/SongMenu.x" > "$OUT/SongMenu.m"
"$LOGOS" -c generator=internal "${PLAYER_LYRIC_LINE_SOURCE:-$SRC/Redesigned/Player/PlayerLyricLine.x}" > "$OUT/PlayerLyricLine.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -g -O0 -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -I"$SRC/Redesigned/ContextMenu" -I"$SRC/Redesigned/Player" -I"$SRC/Shared/Player" -I"$HERE/.." \
    -iquote "$SRC/Core" -Wall -Wno-unused-parameter -Wno-deprecated-declarations \
    "$OUT/ContextMenu.m" "$OUT/PlayerLyricLine.m" "$OUT/SongMenu.m" "$HERE/chapters-check.m" "$SRC/Shared/Player/PlayerVoice.m" \
    "$SRC/Redesigned/Player/PlayerMenu.m" "$SRC/Shared/ContextMenu/MenuLayout.m" \
    "$SRC/Diagnostics/SGPlayerLayout.m" "$SRC/Core/SGDataRoot.m" \
    "$SRC/Shared/TrackColors/TrackColors.m" \
    "$SRC/Shared/SpotifyMetadata/SGTrackReleases.m" \
    "$SRC/Shared/Player/SongMenuAlbum.m" "$SRC/Shared/Player/SongMenuSheet.m" "$SRC/Shared/ArtistBlock/ArtistBlock.m" \
    "$SRC/Shared/Haptics/SGHapticTrack.m" "$SRC/Shared/LikedSongs/ArtistList.m" \
    -I"$SRC/Shared/ContextMenu" "$OUT/SheetMenu.m" "$SRC/Shared/ContextMenu/MenuSettings.m" \
    "$SRC/Redesigned/ContextMenu/FireControl.m" "$SRC/Shared/ContextMenu/SGRContextMenuRows.m" \
    "$SRC/Redesigned/Player/PlayerLyricFit.m" "$SRC/Shared/Lyrics/KaraokeTiming.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    "$SRC/Core/SGLog.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGViewTree.m" "$SRC/Core/SGLocalize.m" \
    "$SRC/Redesigned/Kit/SGRTokens.m" "$SRC/Redesigned/Kit/SGRPass.m" "$SRC/Settings/SGPageStyle.m" "$SRC/Core/SGBackdropLuma.m" "$SRC/../../harness/shared/settings-bars.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    "$HERE/../catalyst-start.c" -Wl,-dead_strip -o "$APP/Contents/MacOS/Check"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.systemmenu.chapterscheck</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" ChaptersCheckApp
codesign -f -s - "$APP" >/dev/null 2>&1
sh "$HERE/../launch-catalyst.sh" "$APP" 'chapters-menu checks: .* right -- PASS' \
    --env "RETRINE_BUNDLE=$ROOT/tweak/layout/Library/Application Support/Retrine.bundle"
