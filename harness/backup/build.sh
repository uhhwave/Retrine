#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
BUILD=$(mktemp -d "${TMPDIR:-/tmp}/retrine-backup.XXXXXX")
device=
trap 'if [ -n "$device" ]; then python3 "$HERE/../sim-pool.py" release "$device"; fi; rm -rf "$BUILD"' EXIT
APP="$BUILD/Backup.app"
if [ "${1:-}" = --catalyst ]; then
    SDK=$(xcrun --sdk macosx --show-sdk-path)
    target=macabi
    contents="$APP/Contents"
    binary="$contents/MacOS/Backup"
    set -- -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" "$HERE/../catalyst-start.c"
else
    SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
    target=simulator
    contents="$APP"
    binary="$APP/Backup"
    set --
fi
mkdir -p "$(dirname "$binary")"
# Exercise the actual pre-hook flag conversions without installing hooks.
sed '/^%hook/,$d' "$SRC/Shared/Flags/Flags.x" > "$BUILD/flag-conversions.inc"
sed '/^static void report/,$d' "$SRC/Shared/Player/PlayerState.x" > "$BUILD/player-state.inc"
sed -n '/^BOOL SG.*Injected(void);$/s/;$/ { return NO; }/p' "$SRC/Shared/Lyrics/Lyrics.h" > "$BUILD/injection-stub.inc"
sed -n '/^static NSString \*hexColor/,/^BOOL SGIsDebugBuild/{ /^BOOL SGIsDebugBuild/!p; }
        /^static NSString \*describeValue/,/^NSString \*SGScreenTree/{ /^NSString \*SGScreenTree/!p; }' "$SRC/Diagnostics/Diagnostics.x" > "$BUILD/mod-state.inc"
xcrun clang -target "$(uname -m)-apple-ios17.0-$target" "$@" -fobjc-arc -Os -Wl,-dead_strip -isysroot "$SDK" \
    -I"$SRC" -I"$BUILD" -I"$SRC/Shared/Flags" -I"$SRC/Shared/Player" -DSG_VERSION=\"test\" \
    "$HERE/check.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLocalize.m" "$SRC/Core/SGGlass.m" "$SRC/Core/SGViewTree.m" \
    "$HERE/../player-layout/fixture.m" \
    "$SRC/Core/SGDataRoot.m" "$SRC/Shared/ArtworkManager/SGArtworkStudio.m" \
    "$SRC/Shared/AnimatedArtwork/SGArtistLogos.m" "$SRC/Shared/AnimatedArtwork/SGArtistLogoMedia.m" \
    -framework ImageIO -framework Vision -framework CoreImage -framework CoreVideo -lz \
    "$SRC/Core/SGLegacyGlass.m" "$SRC/Core/SGGlassTouch.m" "$SRC/Core/SGUIMode.m" -framework QuartzCore -framework CoreGraphics \
    "$SRC/Redesigned/Navbar/NavbarLayout.m" \
    "$SRC/Shared/Navigation/StockNavbar.m" \
    "$SRC/Redesigned/Theme/SGRThemeStore.m" \
    "$SRC/Shared/TrackColors/TrackColors.m" \
    "$SRC/Shared/ContextMenu/MenuLayout.m" \
    "$SRC/Shared/AudioEffects/AudioEffectsPresets.m" "$SRC/Shared/AudioEffects/AudioEffectsSettings.m" \
    -framework UIKit -framework Foundation -framework OSLog -framework UniformTypeIdentifiers -o "$binary"
cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Backup</string>
$(if [ "$target" = macabi ]; then echo '<key>CFBundlePackageType</key><string>APPL</string>'; fi)
<key>CFBundleIdentifier</key><string>com.retrine.backup-check</string>
<key>CFBundleVersion</key><string>1</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneDelegateClassName</key><string>BackupScene</string>
</dict></array></dict></dict>
</dict></plist>
PLIST
codesign -f -s - "$APP" >/dev/null
if [ "$target" = macabi ]; then
    sh "$HERE/../launch-catalyst.sh" "$APP" 'backup: ok'
    exit 0
fi
device=$(python3 "$HERE/../sim-pool.py" create "RetrineBackup-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
xcrun simctl install "$device" "$APP"
python3 -B "$HERE/../sim-launch.py" "$device" com.retrine.backup-check
