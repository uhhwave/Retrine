#!/bin/sh
# Builds the launch check for the Mac as Mac Catalyst, so the tweak's UIKit headers compile and the
# sources go in as the tweak builds them: the flag forcing of Core/, AdBlock.m's forcer, the redesign's
# and the runtime flag catalog.
set -e
cd "$(dirname "$0")"
SRC=../../tweak/Sources
OUT=${OUT:-build}
mkdir -p "$OUT"
SDK=$(xcrun --sdk macosx --show-sdk-path)
IOS="$SDK/System/iOSSupport"
xcrun clang -isysroot "$SDK" -iframework "$IOS/System/Library/Frameworks" -isystem "$IOS/usr/include" \
    -F "$IOS/System/Library/Frameworks" -L "$IOS/usr/lib" -fobjc-arc -O2 -g -Wall -Werror -target $(uname -m)-apple-ios17.0-macabi -I "$SRC" -DSG_VERSION='"0.0.0"' \
    main.m "$SRC"/Core/SGFlagForce.m "$SRC"/Core/SGPrefs.m "$SRC"/Core/SGLog.m "$SRC"/Core/SGUIMode.m "$SRC"/Core/SGCounterStore.m \
    "$SRC"/Shared/AdBlock/AdBlock.m "$SRC"/Shared/Flags/SGFlagCatalog.m "$SRC"/Core/SGLocalize.m "$SRC"/Shared/Flags/AIBadges.m "$SRC"/Redesigned/Kit/SGRedesign.m \
    "$SRC"/Shared/Flags/CacheLimit.m -framework Foundation -framework UIKit -o "$OUT/launch-check"
# The guard of an untested redesign, on a system it takes for one below iOS 26, with its 15 s made 0.3.
sed -e 's/@available(iOS 26\.0, \*)/@available(iOS 99.0, *)/' -e 's/kStarted = 15;/kStarted = 0.3;/' "$SRC"/Core/SGUIMode.m > "$OUT/SGUIMode.m"
grep -q 'iOS 99' "$OUT/SGUIMode.m" && grep -q 'kStarted = 0.3' "$OUT/SGUIMode.m"
xcrun clang -isysroot "$SDK" -iframework "$IOS/System/Library/Frameworks" -isystem "$IOS/usr/include" \
    -F "$IOS/System/Library/Frameworks" -L "$IOS/usr/lib" -fobjc-arc -O2 -g -Wall -Werror -target $(uname -m)-apple-ios17.0-macabi -I "$SRC" -I "$SRC"/Core -DSG_VERSION='"0.0.0"' \
    guard.m "$OUT/SGUIMode.m" "$SRC"/Core/SGPrefs.m "$SRC"/Core/SGLog.m -framework Foundation -framework UIKit -o "$OUT/guard-check"
mkdir -p "$OUT/Retrine.bundle"
python3 -B - "$OUT/Retrine.bundle/flags.plist" <<'PY'
import plistlib, sys
from pathlib import Path
rows = [
    dict(key="ios-account-switching.is_enabled", type="Bool", value=0, lower=0, upper=0),
    dict(key="ios-account-switching.max_accounts", type="Int", value=2, lower=1, upper=10),
    dict(key="ios-feature-adonappopen.enabled", type="Bool", value=1, lower=0, upper=0),
    dict(key="ios-settings-connectivitypageplugin-impl.show_cache_limit_item", type="Bool", value=0, lower=0, upper=0),
]
Path(sys.argv[1]).write_bytes(plistlib.dumps(dict(schemaVersion=1, spotifyVersion="1.0",
    spotifyBuild="123", mainUUID="ab"*16, flags=rows), fmt=plistlib.FMT_BINARY))
PY
echo "built $OUT/launch-check"
