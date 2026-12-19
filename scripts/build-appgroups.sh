#!/usr/bin/env bash
# Builds the App Group shim pipeline.sh loads into the app and its extensions.
#
#   scripts/build-appgroups.sh <out.dylib>
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:?usage: $0 <out.dylib>}"
xcrun --sdk iphoneos clang -target arm64-apple-ios16.0 -dynamiclib -fobjc-arc -Os -framework Foundation -framework Security \
  -install_name @rpath/SpotifyGlassAppGroups.dylib -o "$OUT" "$ROOT/extension/AppGroups/AppGroups.m"
