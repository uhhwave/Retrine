#!/bin/sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
BUILD=$(mktemp -d "${TMPDIR:-/tmp}/retrine-backup.XXXXXX")
device=
trap 'if [ -n "$device" ]; then python3 "$HERE/../sim-pool.py" release "$device"; fi; rm -rf "$BUILD"' EXIT
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
APP="$BUILD/Backup.app"
mkdir -p "$APP"
# Exercise the actual pre-hook flag conversions without installing hooks.
sed '/^%hook/,$d' "$SRC/Shared/Flags/Flags.x" > "$BUILD/flag-conversions.inc"
sed '/^static void report/,$d' "$SRC/Shared/Player/PlayerState.x" > "$BUILD/player-state.inc"
sed -n '/^BOOL SG.*Injected(void);$/s/;$/ { return NO; }/p' "$SRC/Shared/Lyrics/Lyrics.h" > "$BUILD/injection-stub.inc"
sed -n '/^static NSString \*describeValue/,/^NSString \*SGScreenTree/{ /^NSString \*SGScreenTree/!p; }' "$SRC/Diagnostics/Diagnostics.x" > "$BUILD/mod-state.inc"
xcrun -sdk iphonesimulator clang -target $(uname -m)-apple-ios17.0-simulator -fobjc-arc -Os -Wl,-dead_strip -isysroot "$SDK" \
    -I"$SRC" -I"$BUILD" -I"$SRC/Shared/Flags" -I"$SRC/Shared/Player" -DSG_VERSION=\"test\" \
    "$HERE/check.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLocalize.m" "$SRC/Core/SGGlass.m" \
    "$SRC/Core/SGDataRoot.m" "$SRC/Shared/ArtworkManager/SGArtworkStudio.m" \
    "$SRC/Shared/AnimatedArtwork/SGArtistLogos.m" "$SRC/Shared/AnimatedArtwork/SGArtistLogoMedia.m" \
    -framework ImageIO -framework Vision -framework CoreImage -framework CoreVideo -lz \
    "$SRC/Core/SGLegacyGlass.m" "$SRC/Core/SGGlassTouch.m" "$SRC/Core/SGUIMode.m" -framework QuartzCore -framework CoreGraphics \
    "$SRC/Redesigned/Navbar/NavbarLayout.m" \
    "$SRC/Redesigned/Theme/SGRThemeStore.m" \
    "$SRC/Shared/ContextMenu/MenuLayout.m" \
    "$SRC/Shared/AudioEffects/AudioEffectsPresets.m" "$SRC/Shared/AudioEffects/AudioEffectsSettings.m" \
    -framework UIKit -framework Foundation -framework OSLog -framework UniformTypeIdentifiers -o "$APP/Backup"
cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Backup</string>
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
device=$(python3 "$HERE/../sim-pool.py" create "RetrineBackup-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
xcrun simctl install "$device" "$APP"
python3 -B "$HERE/../sim-launch.py" "$device" com.retrine.backup-check
