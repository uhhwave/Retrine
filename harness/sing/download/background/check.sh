#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
SRC=../../../../tweak/Sources
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-models.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
APP="$OUT/Background.app"
ID="app.retrine.test.models.$(uuidgen)"
if [ "$#" -eq 0 ]; then
    SDK=macosx
    TARGET=arm64-apple-macos15.0
    CONTENTS="$APP/Contents"
    BIN=Contents/MacOS
    set -- main.m
else
    SDK=iphonesimulator
    TARGET=arm64-apple-ios17.0-simulator
    DEVICE=$1
    OWN=${2:-}
    CONTENTS="$APP"
    BIN=.
    # Background URLSession requires a matching app identity in the simulator executable.
    cat > "$OUT/entitlements.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>application-identifier</key><string>$ID</string>
</dict></plist>
PLIST
    "${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/ModelDownload/SGModelBackground.x" > "$OUT/SGModelBackground.m"
    set -- sim.m "$OUT/SGModelBackground.m" -include UIKit/UIKit.h -I "$SRC/Shared/ModelDownload" -framework UIKit \
        -Wl,-sectcreate,__TEXT,__entitlements,"$OUT/entitlements.plist" ${OWN:+-DOWN}
fi
mkdir -p "$APP/$BIN"
cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Background</string>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleName</key><string>Background</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/>
<key>UISceneConfigurations</key><dict><key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneConfigurationName</key><string>Main</string><key>UISceneDelegateClassName</key><string>Scene</string></dict></array></dict></dict>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST
xcrun --sdk "$SDK" clang -target "$TARGET" -fobjc-arc -g -O1 -Wall -Werror -Wno-deprecated-declarations \
    -isysroot "$(xcrun --sdk "$SDK" --show-sdk-path)" -I ../shim -I "$SRC" "$@" \
    "$SRC/Shared/ModelDownload/SGModelStore.m" "$SRC/Core/SGLocalize.m" "$SRC/Core/SGDataRoot.m" \
    -framework Foundation -framework Network -o "$APP/$BIN/Background"
codesign -f -s - "$APP"
python3 -B server.py "$APP" "$ID" "${DEVICE:-}" "${OWN:-}"
