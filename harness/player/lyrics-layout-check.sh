#!/bin/sh
# Compile the actual PlayerLyrics.x measurement section and its page turn against UIKit view geometry.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d /tmp/lyrics-layout-check.XXXXXX)
trap 'rm -rf "$OUT"' EXIT
if [ "${HARNESS_DEVICE_PHASE:-}" != ipad ]; then
python3 - "$SRC/Redesigned/Player/PlayerLyrics.x" "$OUT/lyrics-layout-production.inc" <<'PY'
import pathlib
import sys
source = pathlib.Path(sys.argv[1]).read_text()
constants = source[source.index("static const CGFloat kThumbSide"):source.index("static BOOL sg_open;")]
measurements = source[source.index("typedef struct {", source.index("#pragma mark - the measurements")):
                      source.index("#pragma mark - the title row")]
fade = source[source.index("static void fadeControls("):source.index("// Where the lines go on their own")]
stage_path = pathlib.Path(sys.argv[1]).with_name("PlayerLyricsStage.inc")
stage = stage_path.read_text() if stage_path.is_file() else source
turn = stage[stage.index("// The latest turn of the one column's stage"):stage.index("// The layout the queue page was last placed with")]
ride = (source[source.index("// How far the queue page's list has moved from rest"):source.index("#pragma mark - opening and closing")] +
        source[source.index("static CGAffineTransform thumbTransform("):source.index("#pragma mark - the lines on their own")])
header = pathlib.Path(sys.argv[1]).with_name("Player.h").read_text()
safe = header[header.index("static inline CGRect SGRPlayerVisibleSafeArea"):header.index("#pragma mark - the lyrics")]
pathlib.Path(sys.argv[2]).write_text(constants + "\n" + safe + "\n" + measurements + "\n" + ride + "\n" + fade + "\n" + turn)
PY
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$OUT" -I"$SRC" \
    "$HERE/lyrics-layout-check.m" -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
    -o "$OUT/lyrics-layout-check"
"$OUT/lyrics-layout-check"
sed -n '/^static const CGFloat kScreenRadiusFallback/,/^#pragma mark - Compact overlay transition/p' \
    "$SRC/Redesigned/Player/PlayerMorph.x" > "$OUT/morph.inc"
sed -n '/^@interface SGStoredField /,/^@end/p; /^%group SGRCompactDismiss$/,/^%group SGRCompactMorph$/{ /^%group SGRCompactMorph$/!p; }' \
    "$SRC/Redesigned/Player/PlayerMorph.x" > "$OUT/dismiss.x"
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$OUT/dismiss.x" > "$OUT/dismiss.inc"
cat > "$OUT/CompactGestureCoordinator.swift" <<'SWIFT'
import UIKit

@MainActor
final class CompactGestureCoordinator: NSObject {
    private var isDismissing = false
    @objc var atTop = false
    @objc var received = UIGestureRecognizer.State.possible

    @objc func handleDismissPan(_ pan: UIPanGestureRecognizer) {
        received = pan.state
    }

    @objc func scrollPanAction(_ pan: UIPanGestureRecognizer) {
        received = pan.state
        isDismissing = pan.state == .changed && atTop && pan.velocity(in: pan.view).y > 0
    }
}
SWIFT
xcrun swiftc -target $(uname -m)-apple-ios17.0-macabi -sdk "$SDK" -parse-as-library -emit-object -wmo \
    -module-name MainUI_TabBarUIImpl -Fsystem "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I "$SDK/System/iOSSupport/usr/lib/swift" "$SRC/Shared/AlbumQueue/AlbumPage.swift" \
    "$OUT/CompactGestureCoordinator.swift" -o "$OUT/gestures.o"
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$OUT" -I"$SRC" \
    "$OUT/gestures.o" -L"$(dirname "$(xcrun --find swiftc)")/../lib/swift/maccatalyst" -L"$SDK/usr/lib/swift" \
    "$HERE/morph-cancel-check.m" "$SRC/Redesigned/Player/PlayerCoverCD.m" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -o "$OUT/morph"
"$OUT/morph"
fi
if [ "${HARNESS_DEVICE_PHASE:-}" = catalyst ]; then exit 0; fi
python3 "$HERE/ipad-check.py" --screenshots "${PLAYER_SCREENSHOTS:-$OUT/frames}"
