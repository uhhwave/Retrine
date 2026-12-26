#!/bin/bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/../../tweak/Sources"
RUST="$HERE/../../vendor/clover-wgsl"
OUT="$HERE/build"
mkdir -p "$OUT"
pushd "$RUST" >/dev/null
SDKROOT=$(xcrun --sdk macosx --show-sdk-path)
export SDKROOT
cargo build --locked --target-dir build/target
popd >/dev/null
xcrun --sdk macosx clang -arch "$(uname -m)" -fobjc-arc -I"$HERE" -I"$SRC" -I"$RUST/include" \
    -framework AppKit -framework Metal -framework CoreGraphics -framework CoreText -framework ImageIO \
    -lz "$HERE/draft.m" "$SRC/Core/SGFileHash.m" "$SRC/Shared/ShaderPort/Draft.m" "$SRC/Shared/ShaderPort/Zip.m" \
    "$RUST/build/target/debug/libclover_wgsl.a" -o "$OUT/clover-draft"
python3 - "$OUT/draft.zip" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], 'w', compression=zipfile.ZIP_DEFLATED) as draft:
    draft.writestr('manifest.json', '{"contract":1,"name":"Gradient","kind":"player","uses":["layout","device"],"params":[{"id":"tint","type":"color","slot":9},{"id":"gain","type":"float","slot":7,"default":0.5}]}')
    draft.writestr('shader.wgsl', 'fn demo(uv:vec2f)->vec4f {return vec4f(demoSafeArea(uv), frame.isTablet, params.gain, 1.);}')
with zipfile.ZipFile(sys.argv[1]+'.unsupported', 'w') as draft:
    draft.writestr('manifest.json', '{"contract":1,"name":"Key","kind":"player"}')
    draft.writestr('shader.wgsl', 'fn demo(uv:vec2f)->vec4f {return vec4f(demoKey(1));}')
with zipfile.ZipFile(sys.argv[1]+'.bar', 'w') as draft:
    draft.writestr('manifest.json', '{"contract":1,"name":"Rail","kind":"tabbar","layers":["glass","front"],"uses":["touch"]}')
    draft.writestr('shader.wgsl', 'fn demo(uv:vec2f)->vec4f {return vec4f(frame.railPress.z,frame.downCount,frame.newDowns,1.);}')
with zipfile.ZipFile(sys.argv[1]+'.quiet', 'w') as draft:
    draft.writestr('manifest.json', '{"contract":1,"name":"Quiet","kind":"tabbar"}')
    draft.writestr('shader.wgsl', 'fn demo(uv:vec2f)->vec4f {return vec4f(frame.railFold,frame.railPlane,uv.x,1.);}')
PY
"$OUT/clover-draft" "$OUT/draft.zip"
