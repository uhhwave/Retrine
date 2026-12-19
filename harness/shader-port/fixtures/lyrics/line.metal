#include <metal_stdlib>
using namespace metal;
struct CloverLine {
    float4 rect;
    float2 size;
    float scale, fade;
    float4 texRect;
    float texelsPerPoint, em, index, kind, distance, state, singing, opacity;
    float start, end, duration, now, progress, sungEnd, seed, side, align, blur;
    float wordCount, rowCount, activeWord, lineTiming, parts, pad;
    float2 velocity;
    float nextStart, prevEnd;
};
struct Frame { float time; float4 resolution; };
struct Out { float4 position [[position]]; float2 local [[user(loc0)]]; };
vertex Out cloverLineVertex(uint i [[vertex_id]], constant Frame &frame [[buffer(0)]], constant CloverLine &line [[buffer(1)]]) {
    float2 uv = float2(i & 1, i >> 1);
    float2 local = line.texRect.xy + uv * line.texRect.zw;
    float2 p = (line.rect.xy + local * line.scale) * frame.resolution.z / frame.resolution.xy;
    return {float4(2*p.x-1,1-2*p.y,0,1), local};
}
fragment float4 cloverLineFragment(Out in [[stage_in]], constant Frame &frame [[buffer(0)]],
        constant CloverLine &line [[buffer(1)]], texture2d<float> cloverGlyphTexture [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 uv = (in.local - line.texRect.xy) / line.texRect.zw;
    float alpha = cloverGlyphTexture.sample(s,uv).r * line.opacity * line.fade;
    return float4(0.5 + 0.5 * sin(frame.time),1,1,1) * alpha;
}
