#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export CARGO_TARGET_DIR="$PWD/build/target"
SDKROOT=$(xcrun --sdk macosx --show-sdk-path)
export SDKROOT
cargo test --locked
cargo test --locked --release --target "$(rustc --print host-tuple)" compiler_panic_returns_a_c_error
cargo build --locked
cc=(xcrun --sdk macosx clang -arch "$(uname -m)")
"${cc[@]}" -Iinclude tests/smoke.c "$CARGO_TARGET_DIR/debug/libclover_wgsl.a" -o build/smoke
build/smoke tests/smoke.wgsl build/smoke.metal
"${cc[@]}" -fobjc-arc -framework Foundation -framework Metal tests/compile.m -o build/compile
build/compile build/smoke.metal
