#!/usr/bin/env bash
# Builds the App Group shim pipeline.sh loads into the app and its extensions.
#
#   scripts/build-appgroups.sh <out.dylib>
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:?usage: $0 <out.dylib>}"
if xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
  CC=(xcrun --sdk iphoneos clang)
else
  SDK="$(find "${THEOS:-$HOME/theos}/sdks" -maxdepth 1 -name 'iPhoneOS*.sdk' | sort -V | tail -1)"
  [ -n "$SDK" ] || { echo "no iPhoneOS SDK in Xcode or Theos" >&2; exit 1; }
  CC=(clang -isysroot "$SDK")
fi
"${CC[@]}" -target arm64-apple-ios16.0 -dynamiclib -fobjc-arc -Os -framework Foundation -framework Security \
  -install_name @rpath/SpotifyGlassAppGroups.dylib -o "$OUT" "$ROOT/extension/AppGroups/AppGroups.m"
