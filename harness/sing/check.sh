#!/bin/sh
# Every check of the engine and stage that needs no model.
#   ./build.sh && ./check.sh
set -e
cd "$(dirname "$0")"
build/sing spatial
build/sing regressions
build/stage
bash download/background/check.sh
