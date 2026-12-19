// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
struct CloverFrame {
    time: f32,
    aspect: f32,
    resolution: vec4<f32>,
    paramSlots: array<vec4<f32>, 4>,
    paramSlotsMore: array<vec4<f32>, 4>,
};
@group(0) @binding(0) var<uniform> frame: CloverFrame;
@group(0) @binding(1) var cloverSampler: sampler;
@group(0) @binding(2) var cloverArtworkTexture: texture_2d<f32>;
@group(0) @binding(3) var cloverLyricsTexture: texture_2d<f32>;
@group(0) @binding(4) var cloverSoundTexture: texture_2d<f32>;
@group(0) @binding(5) var cloverPreviousTexture: texture_2d<f32>;
@group(0) @binding(6) var cloverTextTexture: texture_2d<f32>;
@group(0) @binding(7) var cloverStateTexture: texture_2d<f32>;

@vertex
fn cloverVertex(@builtin(vertex_index) i: u32) -> @builtin(position) vec4<f32> {
    let p = vec2<f32>(f32((i << 1u) & 2u), f32(i & 2u));
    return vec4<f32>(p * 2.0 - 1.0, 0.0, 1.0);
}
@fragment
fn cloverFragment(@builtin(position) p: vec4<f32>) -> @location(0) vec4<f32> {
    let uv = p.xy / frame.resolution.xy;
    return (textureSample(cloverArtworkTexture, cloverSampler, uv)
        + textureSample(cloverLyricsTexture, cloverSampler, uv)
        + textureSample(cloverSoundTexture, cloverSampler, uv)
        + textureSample(cloverPreviousTexture, cloverSampler, uv)
        + textureSample(cloverTextTexture, cloverSampler, uv)
        + textureSample(cloverStateTexture, cloverSampler, uv)) / 6.0
        + frame.paramSlots[0] + frame.paramSlotsMore[3] * frame.time;
}
@fragment
fn cloverStateFragment(@builtin(position) p: vec4<f32>) -> @location(0) vec4<f32> {
    return textureLoad(cloverStateTexture, vec2<i32>(p.xy), 0) + frame.paramSlots[1];
}
