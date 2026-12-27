#!/bin/sh
# Builds the system menu harness for the simulator: ContextMenu.x's hooks and PlayerMenu.m run for real
# on a mock of Spotify's context menu sheet.
set -e
SRC=$(cd "$(dirname "$0")/../../tweak/Sources" && pwd)
OUT=${HARNESS_BUILD_DIR:-$(dirname "$0")/build}
rm -rf "$OUT"; mkdir -p "$OUT/gen" "$OUT/SystemMenuHarness.app"
# A source copy can mutate request ownership or sheet recognition for delayed-presentation checks.
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "${CONTEXT_MENU_SOURCE:-$SRC/Redesigned/ContextMenu/ContextMenu.x}" > "$OUT/gen/ContextMenu.m"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/ContextMenu/SGRDropdownButtons.x" > "$OUT/gen/DropdownButtons.m"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Player/PlayerTitle.x" > "$OUT/gen/PlayerTitle.m"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/Player/PodcastSleepTimerSheet.x" > "$OUT/gen/PodcastSleepTimerSheet.m"
sh "$(dirname "$0")/../prefs/mode-source.sh" "$SRC" > "$OUT/gen/SGUIMode.m"

SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun -sdk iphonesimulator clang -target $(uname -m)-apple-ios17.4-simulator -fobjc-arc -g -O0 \
    -I"$SRC" -I"$SRC/Redesigned/ContextMenu" -I"$SRC/Redesigned/Player" -isysroot "$SDK" -Wno-deprecated-declarations \
    "$(dirname "$0")/main.m" "$(dirname "$0")/../scene.m" "$(dirname "$0")/../tabbar/touch.m" "$OUT"/gen/*.m "$SRC"/Redesigned/Player/PlayerMenu.m "$SRC"/Redesigned/ContextMenu/FireControl.m "$SRC"/Shared/ContextMenu/SGRContextMenuRows.m \
    -iquote "$SRC/Core" "$SRC"/Core/SGLog.m "$SRC"/Core/SGPrefs.m "$SRC"/Core/SGViewTree.m "$SRC"/Core/SGLocalize.m "$SRC"/Core/SGVisualMode.m \
    "$SRC/Diagnostics/SGPlayerLayout.m" "$SRC/Core/SGDataRoot.m" "$SRC/Settings/SGMarquee.m" \
    "$SRC/Shared/Player/PodcastChapters.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    "$SRC/Shared/Player/SongMenuSheet.m" "$SRC/Shared/Player/SongMenuAlbum.m" \
    -include "$(dirname "$0")/focus.h" "$(dirname "$0")/focus.m" \
    "$SRC"/Redesigned/Album/AlbumCoverMenu.m "$(dirname "$0")/cover-fixture.m" -framework PhotosUI -framework UniformTypeIdentifiers \
    "$SRC"/Shared/ContextMenu/MenuLayout.m \
    "$SRC/Shared/TrackColors/TrackColors.m" \
    "$SRC"/Redesigned/ContextMenu/SGRDropdownController.m "$SRC"/Redesigned/Kit/SGRSurface.m "$SRC"/Redesigned/Kit/SGRPass.m \
    "$SRC"/Core/SGGlass.m "$SRC"/Core/SGLegacyGlass.m "$SRC"/Core/SGGlassTouch.m \
    -framework UIKit -framework IOKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    -o "$OUT/SystemMenuHarness.app/SystemMenuHarness"

cat > "$OUT/SystemMenuHarness.app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SystemMenuHarness</string>
<key>CFBundleIdentifier</key><string>com.retrine.systemmenuharness</string>
<key>CFBundleName</key><string>SystemMenuHarness</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UIUserInterfaceStyle</key><string>Dark</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
  <key>UIApplicationSupportsMultipleScenes</key><false/>
  <key>UISceneConfigurations</key><dict>
    <key>UIWindowSceneSessionRoleApplication</key><array><dict>
      <key>UISceneConfigurationName</key><string>Default</string>
      <key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
    </dict></array>
  </dict>
</dict>
</dict></plist>
PLIST
echo "built $OUT/SystemMenuHarness.app"
