#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-podcast.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
APP=$OUT/Check.app
mkdir -p "$APP/Contents/MacOS"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Podcast/Podcast.x" > "$OUT/Podcast.m"
{
    cat <<'CLOCK'
#import "Headers/SPTPlayer.h"
#import "Shared/Player/SpeedPitch.h"
#import <stdatomic.h>
static atomic_bool sg_remoteClock;
static float sg_speedBits = 1.25f;
static float loadFloat(float *value) { return *value; }
CLOCK
    sed -n '/^#pragma mark - Spotify.s clock$/,/^- (double)position {/ { /^- (double)position {/!p; }' "$SRC/Shared/Player/SpeedPitch.x"
    printf '%%end\n%%ctor { %%init(SPTPlayerState = NSClassFromString(@"TestSnapshot")); }\n'
} > "$OUT/Clock.x"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$OUT/Clock.x" > "$OUT/Clock.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$SRC/Redesigned/Podcast" \
    "$HERE/check.m" "$OUT/Podcast.m" "$OUT/Clock.m" "$SRC/Redesigned/Podcast/Pages.m" "$SRC/Redesigned/Podcast/Episode.m" \
    "$SRC/Redesigned/Podcast/EpisodeSheet.m" "$SRC/Redesigned/Kit/SGRPass.m" "$SRC/Redesigned/Kit/SGRSurface.m" \
    "$SRC/Redesigned/Kit/SGRGlass.m" "$SRC/Core/SGGlass.m" "$SRC/Core/SGLegacyGlass.m" "$SRC/Core/SGGlassTouch.m" \
    "$SRC/Core/SGViewTree.m" "$SRC/Core/SGTopController.m" "$SRC/Core/SGLog.m" "$HERE/../catalyst-start.c" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -o "$APP/Contents/MacOS/Check"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundleIdentifier</key><string>com.retrine.podcast-check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" PodcastScene
codesign -f -s - "$APP" >/dev/null
sh "$HERE/../launch-catalyst.sh" "$APP" 'Podcast checks: PASS'
