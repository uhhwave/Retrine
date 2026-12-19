#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export CARGO_TARGET_DIR="$PWD/build/target"
export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-16.0}"
target=aarch64-apple-ios
lib="$(rustc --print sysroot)/lib/rustlib/$target/lib"
if compgen -G "$lib/libstd-*.rlib" >/dev/null; then
    cargo build --locked --release --target "$target"
else
    RUSTC_BOOTSTRAP=1 cargo build --locked -Zbuild-std=std,panic_unwind --release --target "$target"
fi
mkdir -p build/ios
archive="$CARGO_TARGET_DIR/$target/release/libclover_wgsl.a"
if ! cmp -s "$archive" build/ios/libclover_wgsl.a; then
    cp "$archive" build/ios/
fi
