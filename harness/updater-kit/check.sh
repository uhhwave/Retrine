#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/retrine-kit.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
python3 -B "$HERE/fixtures.py" "$OUT" create
xcrun clang -target "$(uname -m)-apple-ios16.0-macabi" -fobjc-arc -Wall -Werror -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" \
    "$SRC/App/About/Updater/SGUpdaterKit.m" "$SRC/App/About/Updater/SGUpdaterArchive.m" \
    "$SRC/App/About/Updater/SGUpdaterArchiveImage.m" "$SRC/Core/SGFileHash.m" "$SRC/Core/SGLocalize.m" "$HERE/check.m" \
    -framework UIKit -framework Foundation -lz -o "$OUT/installed/updater-kit"
"$OUT/installed/updater-kit" "$OUT"
python3 -B "$HERE/fixtures.py" "$OUT" verify
