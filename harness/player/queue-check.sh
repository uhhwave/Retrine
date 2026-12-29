#!/bin/sh
# Compile the complete queue controller, with Spotify as the only behavioral double.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d /tmp/player-queue-check.XXXXXX)
trap 'rm -rf "$OUT"' EXIT
APP=$OUT/Check.app
mkdir -p "$APP/Contents/MacOS"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun swiftc -target $(uname -m)-apple-ios17.0-macabi -sdk "$SDK" -parse-as-library -emit-object \
    -module-name MainUI_TabBarUIImpl -Fsystem "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I "$SDK/System/iOSSupport/usr/lib/swift" -o "$OUT/gestures.o" - <<'SWIFT'
import UIKit

@MainActor final class CompactGestureCoordinator: NSObject, UIGestureRecognizerDelegate {
    @objc lazy var dismissPanGesture = UIPanGestureRecognizer()
}
@MainActor final class DuoDismissGestureCoordinator: NSObject, UIGestureRecognizerDelegate {
    @objc lazy var dismissPanGesture = UIPanGestureRecognizer()
}
@MainActor final class GestureCoordinator: NSObject, UIGestureRecognizerDelegate {
    @objc lazy var collapsePanGesture = UIPanGestureRecognizer()
}
SWIFT
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -g -O0 -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" \
    -Wno-deprecated-declarations -DSGR_QUEUE_TEST_CLOCK -include "$HERE/queue-activity.h" \
    "$OUT/gestures.o" "$HERE/../tabbar/touch.m" -framework IOKit -L"$(dirname "$(xcrun --find swiftc)")/../lib/swift/maccatalyst" -L"$SDK/usr/lib/swift" \
    -x objective-c "$HERE/../catalyst-start.c" \
    "$SRC/Redesigned/Player/PlayerQueue.m" "$HERE/queue-check.m" "$HERE/../scene.m" \
    "$SRC/Shared/Player/SGQueueEdit.m" "$SRC/Shared/AdBlock/Protobuf.m" "$SRC/Shared/SpotifyMetadata/SGShowCover.m" \
    "$SRC/Redesigned/Kit/SGRPlayingBarsView.m" \
    "$SRC/Core/SGVisualMode.m" "$SRC/Redesigned/Kit/SGRModeCover.m" \
    "$SRC/Redesigned/Kit/SGRMotionPolicy.m" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
    -o "$APP/Contents/MacOS/Check"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Check</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIdentifier</key><string>com.retrine.player.queuecheck</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
sh "$HERE/../catalyst-scene.sh" "$APP" SGRHarnessScene
codesign -f -s - "$APP" >/dev/null 2>&1
sh "$HERE/../launch-catalyst.sh" "$APP" 'queue checks: \([1-9][0-9]*\) of \1 right -- PASS' \
    --env "QUEUE_SCREENSHOT=${QUEUE_SCREENSHOT:-}" --args -ApplePersistenceIgnoreState YES
