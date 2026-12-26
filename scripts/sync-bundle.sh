#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE="${1:?expected a Retrine.bundle path}"
SOURCES=("$ROOT/tweak/layout/Library/Application Support/Retrine.bundle/")
if [ "${CLOVER:-1}" = 1 ]; then
  SOURCES+=("$ROOT/tweak/CloverShaders")
fi
rsync -a --delete --exclude=flags.plist "${SOURCES[@]}" "$BUNDLE/"
cp "$ROOT/vendor/zsign/LICENSE" "$BUNDLE/Zsign-LICENSE.txt"
if [ "${CLOVER:-1}" = 1 ]; then
  cp "$ROOT/vendor/clover-wgsl/THIRD_PARTY_LICENSES.txt" "$BUNDLE/Clover-THIRD_PARTY_LICENSES.txt"
fi
