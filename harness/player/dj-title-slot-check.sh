#!/bin/sh
# Scenario 4: AI DJ button relocation into PlayerTitle.x's single auxiliary slot (real PlayerTitle.x + DJPlayer.x
# compiled through Logos on the iOS Simulator).
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
LOGOS=${THEOS:-$HOME/theos}/bin/logos.pl
OUT=$(mktemp -d "${TMPDIR:-/tmp}/player-dj-title-slot.XXXXXX")
device=
trap 'if [ -n "$device" ]; then python3 "$HERE/../sim-pool.py" release "$device"; fi; rm -rf "$OUT"' EXIT
APP=$OUT/Check.app
mkdir -p "$APP"
"$LOGOS" -c generator=internal "${PLAYER_TITLE_SOURCE:-$SRC/Redesigned/Player/PlayerTitle.x}" > "$OUT/PlayerTitle.m"
"$LOGOS" -c generator=internal "${DJ_PLAYER_SOURCE:-$SRC/Redesigned/Player/DJPlayer.x}" > "$OUT/DJPlayer.m"
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun -sdk iphonesimulator clang -target $(uname -m)-apple-ios17.0-simulator -fobjc-arc -g -O0 -isysroot "$SDK" \
    -I"$SRC" -I"$SRC/Redesigned/Player" -I"$HERE" -Wall -Wno-unused-parameter -Wno-deprecated-declarations \
    "$OUT/PlayerTitle.m" "$OUT/DJPlayer.m" "$HERE/dj-title-slot-check.m" \
    "$SRC/Diagnostics/SGPlayerLayout.m" "$SRC/Core/SGDataRoot.m" "$SRC/Settings/SGMarquee.m" \
    "$SRC/Redesigned/Kit/SGRGlyph.m" "$SRC/Settings/SGPageStyle.m" "$SRC/Core/SGBackdropLuma.m" "$SRC/../../harness/shared/settings-bars.m" "$SRC/Redesigned/Kit/SGRTokens.m" \
    "$SRC/Core/SGViewTree.m" "$SRC/Core/SGLocalize.m" "$SRC/Core/SGVisualMode.m" "$HERE/../no-restart.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -framework Symbols \
    -Wl,-dead_strip -o "$APP/Check"
cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundleIdentifier</key><string>com.retrine.player.djtitleslotcheck</string>
<key>CFBundleVersion</key><string>1</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneDelegateClassName</key><string>DJCheckScene</string>
</dict></array></dict></dict>
</dict></plist>
PLIST
codesign -f -s - "$APP" >/dev/null 2>&1
device=$(python3 "$HERE/../sim-pool.py" create "RetrineDJTitle-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
xcrun simctl install "$device" "$APP"
python3 -B "$HERE/../sim-launch.py" "$device" com.retrine.player.djtitleslotcheck
