#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
SRC=../../tweak/Sources
OUT=${OUT:-build}
if [[ ${1:-} == run ]]; then
    OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-editor.XXXXXX")
    udid=""
    cleanup() {
        if [[ -n "$udid" ]]; then python3 ../sim-pool.py release "$udid"; fi
        rm -rf "$OUT"
    }
    trap cleanup EXIT
    trap 'exit 143' TERM INT
fi
APP="$OUT/SponsorBlockHarness.app"
mkdir -p "$APP"
cat > "$OUT/entitlements.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>application-identifier</key><string>com.retrine.sponsorblockharness</string>
</dict></plist>
PLIST
xcrun -sdk iphonesimulator clang -target "$(uname -m)-apple-ios17.0-simulator" -fobjc-arc -g -Wall -Wno-deprecated-declarations \
    -I"$SRC" -DSG_VERSION=\"harness\" -DSG_SPONSORBLOCK_MOCK=1 sim.m ../scene.m \
    "$SRC"/Shared/SponsorBlock/SGSponsorBlockEditor.m "$SRC"/Shared/SponsorBlock/SGSponsorBlockContribute.m \
    "$SRC"/Shared/SponsorBlock/SponsorBlockAPI.m "$SRC"/Shared/SponsorBlock/SponsorBlockModel.m \
    "$SRC"/Shared/AnimatedArtwork/SGCatalogStore.m "$SRC"/Core/SGDataRoot.m "$SRC"/Core/SGFolderLimit.m \
    "$SRC"/Shared/SponsorBlock/SponsorBlockPrefs.m "$SRC"/Core/SGKeychain.m "$SRC"/Core/SGPrefs.m \
    -framework UIKit -framework Security -framework CoreGraphics -framework Foundation -framework QuartzCore \
    -Wl,-sectcreate,__TEXT,__entitlements,"$OUT/entitlements.plist" -o "$APP/SponsorBlockHarness"
cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SponsorBlockHarness</string>
<key>CFBundleIdentifier</key><string>com.retrine.sponsorblockharness</string>
<key>CFBundleName</key><string>SponsorBlockHarness</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UILaunchScreen</key><dict/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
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
echo "built $APP"
if [[ ${1:-} == run ]]; then
    udid=$(python3 ../sim-pool.py create "SponsorBlock-editor-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
    xcrun simctl install "$udid" "$APP"
    python3 mock.py 1 python3 ../sim-launch.py --timeout 180 "$udid" com.retrine.sponsorblockharness | tee "$OUT/result"
    grep -q 'PASS SponsorBlock editor' "$OUT/result"
fi
