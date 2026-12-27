#import <CoreMotion/CoreMotion.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <simd/simd.h>
#import "Core/SGCore.h"
#import "Redesigned/Album/Album.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Artist.h"
#import "ArtistLogoEffect.h"

static const double kFramesPerSecond = 30;
// A frame late by more than this moves the light as if it were this late, so it never jumps after a hitch.
static const CFTimeInterval kLongestStep = 0.1;
// How fast the light follows the tilt, how far it has to have gone to be drawn again, and the tilt, as a share of
// gravity, that takes it from the middle to the edge.
static const double kFollow = 7, kPoseStep = 0.004, kFullTilt = 0.34;
// The way the phone is held becomes level again over about this many seconds.
static const double kLevelSeconds = 4;
// The light's drift with no tilt to follow: its reach and its speed in radians a second, across and down.
static const CGPoint kDriftReach = {0.8, 0.45}, kDriftSpeed = {0.55, 0.37};
// Where the light rests in a still frame.
static const CGPoint kStillPose = {-0.22, -0.18};
// The effects' time wraps here, far past where a float has lost a frame's worth of it.
static const double kTimeWrap = 3600;
// The picture's coverage softened by these many points: its bevel's edge, its bevel's body and its glow.
static const CGFloat kEdgeSoftness = 0.8, kBodySoftness = 2.4, kGlowSoftness = 6;
static const CGFloat kGlowMargin = 20;
static const CGFloat kMostPixels = 2048;
enum { kMostFailures = 3 };

SGRLogoEffect SGRArtistLogoEffect(void) {
    NSInteger index = SGInt(SGRKeyArtistLogoEffect, SGRLogoEffectOff);
    return index > SGRLogoEffectOff && index < SGRLogoEffectCount ? (SGRLogoEffect)index : SGRLogoEffectOff;
}

SGRLogoEffect SGRAlbumLogoEffect(void) {
    return SGEnabled(SGRKeyAlbumLogoEffect) ? SGRArtistLogoEffect() : SGRLogoEffectOff;
}

NSArray<NSString *> *SGRLogoEffectNames(void) {
    return @[
        SGL(@"common.off", @"Off"),
        SGL(@"settings.artist.logo_effect.sheen", @"Sheen"),
        SGL(@"settings.artist.logo_effect.chrome", @"Chrome"),
        SGL(@"settings.artist.logo_effect.gold", @"Gold foil"),
        SGL(@"settings.artist.logo_effect.holographic", @"Holographic"),
        SGL(@"settings.artist.logo_effect.neon", @"Neon glow"),
        SGL(@"settings.artist.logo_effect.glass", @"Frosted glass"),
        SGL(@"settings.artist.logo_effect.emboss", @"Emboss"),
        SGL(@"settings.artist.logo_effect.rainbow", @"Rainbow"),
        SGL(@"settings.artist.logo_effect.sparkle", @"Sparkle"),
        SGL(@"settings.artist.logo_effect.pearl", @"Mother-of-pearl"),
        SGL(@"settings.artist.logo_effect.liquid_glass", @"Liquid glass"),
        SGL(@"settings.artist.logo_effect.titanium", @"Brushed titanium"),
        SGL(@"settings.artist.logo_effect.prism", @"Prism"),
    ];
}

BOOL SGRLogoEffectDrifts(SGRLogoEffect effect) {
    switch (effect) {
        case SGRLogoEffectSheen: case SGRLogoEffectHolographic: case SGRLogoEffectNeon:
        case SGRLogoEffectRainbow: case SGRLogoEffectSparkle: case SGRLogoEffectPearl:
        case SGRLogoEffectPrism: return YES;
        default: return NO;
    }
}

CGFloat SGRLogoEffectMargin(SGRLogoEffect effect) {
    return effect == SGRLogoEffectNeon ? kGlowMargin : 0;
}

#pragma mark - the shaders

// In the shader's order and layout.
typedef struct {
    simd_float4 ink;     // rgb, and 1 where it replaces the picture's colors
    simd_float2 size;    // of the plate, in points
    simd_float2 light;   // -1 to 1 across and down
    float time;
    int effect;
    float paper;         // 1 on a light page
    float pad;
} EffectUniforms;
_Static_assert(sizeof(EffectUniforms) == 48, "Metal U layout");

static NSString *const kShader = @"#include <metal_stdlib>\n"
"using namespace metal;\n"
"struct U { float4 ink; float2 size; float2 light; float time; int effect; float paper; float pad; };\n"
"struct V { float4 position [[position]]; float2 uv; };\n"
"vertex V logoVertex(uint id [[vertex_id]]) {\n"
"    float2 p = float2((id << 1) & 2, id & 2);\n"
"    V v;\n"
"    v.position = float4(p * 2.0 - 1.0, 0.0, 1.0);\n"
"    v.uv = float2(p.x, 1.0 - p.y);\n"
"    return v;\n"
"}\n"
"static float hash(float2 p) {\n"
"    float3 q = fract(float3(p.xyx) * 0.1031);\n"
"    q += dot(q, q.yzx + 33.33);\n"
"    return fract((q.x + q.y) * q.z);\n"
"}\n"
"static float noise(float2 p) {\n"
"    float2 i = floor(p), f = fract(p);\n"
"    f = f * f * (3.0 - 2.0 * f);\n"
"    return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x), f.y);\n"
"}\n"
"static float cloud(float2 p) { return noise(p) * 0.57 + noise(p * 2.1 + 7.3) * 0.29 + noise(p * 4.3 + 17.1) * 0.14; }\n"
"static float3 spectrum(float h) { return 0.5 + 0.5 * cos(6.28318 * (h + float3(0.0, 0.67, 0.33))); }\n"
"static float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }\n"
"static float raised(float4 r) { return r.r * 0.4 + r.g * 0.6; }\n"
// What polished metal mirrors, from the sky over it (0) past a hard horizon to the ground (1).
"static float3 chromeAt(float t) {\n"
"    float3 sky = mix(float3(0.36, 0.45, 0.60), float3(0.97, 0.985, 1.0), smoothstep(0.0, 0.46, t));\n"
"    float3 ground = mix(float3(0.30, 0.32, 0.38), float3(0.93, 0.94, 0.97), smoothstep(0.50, 0.98, t));\n"
"    return mix(sky, ground, smoothstep(0.475, 0.515, t));\n"
"}\n"
"static float3 goldAt(float t) {\n"
"    float3 low = mix(float3(0.45, 0.25, 0.06), float3(0.84, 0.58, 0.20), smoothstep(0.0, 0.38, t));\n"
"    return mix(low, float3(1.0, 0.91, 0.62), smoothstep(0.38, 0.86, t));\n"
"}\n"
// A four pointed star at the middle of `q`, `reach` points from tip to tip.
"static float star(float2 q, float reach) {\n"
"    float2 a = abs(q) / max(reach, 0.01);\n"
"    float rays = max(0.0, 1.0 - a.x * 2.0) * exp(-a.y * 26.0) + max(0.0, 1.0 - a.y * 2.0) * exp(-a.x * 26.0);\n"
"    return rays + exp(-dot(q, q) / (reach * reach * 0.012 + 0.05));\n"
"}\n"
"static float sparkles(float2 p, float cell, float salt, float time, float2 light) {\n"
"    float2 at = floor(p / cell);\n"
"    float sum = 0.0;\n"
"    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {\n"
"        float2 c = at + float2(x, y);\n"
"        float a = hash(c + salt), b = hash(c + salt + 41.0), s = hash(c + salt + 89.0);\n"
"        float2 middle = (c + 0.18 + 0.64 * float2(a, b)) * cell;\n"
"        float beat = sin(6.28318 * (s + time * (0.16 + 0.16 * a)) + dot(light, float2(3.4, 2.6)) * (b > 0.5 ? 1.0 : -1.0));\n"
"        float on = smoothstep(0.35, 1.0, beat);\n"
"        sum += on * star(p - middle, cell * (0.55 + 0.75 * s) * (0.5 + 0.5 * on));\n"
"    }\n"
"    return sum;\n"
"}\n"
"fragment float4 logoFragment(V in [[stage_in]], constant U &u [[buffer(0)]], texture2d<float> art [[texture(0)]],\n"
"                             texture2d<float> relief [[texture(1)]], sampler s [[sampler(0)]]) {\n"
"    float2 p = in.uv * u.size, texel = 0.5 / u.size;\n"
"    float4 picture = art.sample(s, in.uv);\n"
"    float a = picture.a;\n"
"    float3 base = u.ink.a > 0.5 ? u.ink.rgb : (a > 0.0 ? picture.rgb / a : float3(0.0));\n"
"    float4 r = relief.sample(s, in.uv);\n"
"    float2 slope = float2(raised(relief.sample(s, in.uv + float2(texel.x, 0))) - raised(relief.sample(s, in.uv - float2(texel.x, 0))),\n"
"                          raised(relief.sample(s, in.uv + float2(0, texel.y))) - raised(relief.sample(s, in.uv - float2(0, texel.y))));\n"
"    float3 n = normalize(float3(-slope * 3.4, 1.0));\n"
"    float3 lamp = normalize(float3(-0.35 + u.light.x * 1.3, -0.65 + u.light.y * 1.1, 0.9));\n"
"    float3 halfway = normalize(lamp + float3(0, 0, 1));\n"
"    float glint = pow(saturate(dot(n, halfway)), 48.0), edge = 1.0 - n.z;\n"
"    float lit = dot(n, lamp) - lamp.z;\n"
"    float across = p.x / u.size.x, down = p.y / u.size.y, wide = u.size.x / max(u.size.y, 1.0);\n"
"    float3 c = base;\n"
"    float cover = a;\n"
"    switch (u.effect) {\n"
// Sheen: the picture's own colors a step down, and a soft band of light crossing them at a slant.
"    case 1: {\n"
"        float d = across + (down - 0.5) * 0.55 / wide - (0.5 + u.light.x * 0.62);\n"
"        float band = exp(-d * d / 0.0072) + 0.4 * exp(-(d - 0.16) * (d - 0.16) / 0.0007);\n"
"        c = base * (0.70 + lit * 0.5);\n"
"        c = mix(c, mix(float3(1.0), base, 0.12), saturate(band) * mix(1.0, 0.62, u.paper));\n"
"        break;\n"
"    }\n"
"    case 2: {\n"
"        float ripple = sin(across * 9.0 + u.light.x * 2.4) * 0.05 + sin(across * 23.0 - u.light.x * 3.0) * 0.018;\n"
"        c = chromeAt(saturate(0.50 + (down - 0.5) * 0.62 + n.y * 0.62 + n.x * 0.14 + u.light.y * 0.22 + ripple));\n"
"        c += glint * edge * 1.1;\n"
"        break;\n"
"    }\n"
// Gold foil: pressed flat, never quite flat, so every crease mirrors a little to one side.
"    case 3: {\n"
"        float2 q = p * 0.16;\n"
"        float2 crease = float2(cloud(q + 3.1) - cloud(q + 3.1 + float2(0.35, 0)), cloud(q + 3.1) - cloud(q + 3.1 + float2(0, 0.35)));\n"
"        float2 m = n.xy + crease * 1.5;\n"
"        float t = 0.60 - m.y * 0.62 - m.x * 0.34 + sin((across * 1.4 + down * 0.5 - u.light.x * 0.55) * 6.28318) * 0.17 - u.light.y * 0.12;\n"
"        c = goldAt(saturate(t));\n"
"        float spark = smoothstep(0.80, 1.0, noise(p * 1.35)) * smoothstep(0.55, 0.95, t);\n"
"        c += spark * 0.35 + glint * edge * float3(0.9, 0.8, 0.5);\n"
"        break;\n"
"    }\n"
// Holographic: a silver film ruled so finely that the angle picks the color.
"    case 4: {\n"
"        float sweep = across * 1.5 + down * 0.55 / wide + cloud(p * 0.035) * 0.75 + n.x * 0.35 + n.y * 0.25;\n"
"        float3 film = spectrum(sweep + u.light.x * 0.75 + u.light.y * 0.45);\n"
"        float ruled = 0.93 + 0.07 * sin((p.x + p.y) * 2.6);\n"
"        float flare = 0.5 + 0.5 * sin((sweep * 1.7 - u.light.x * 1.1) * 6.28318);\n"
"        c = mix(float3(0.80, 0.83, 0.88), film, 0.62) * ruled + pow(flare, 5.0) * 0.38;\n"
"        c += glint * edge * 0.8 + lit * 0.35;\n"
"        break;\n"
"    }\n"
// Neon: a lit tube, white where it is thickest, and its light on the page around it.
"    case 5: {\n"
"        float3 gas = mix(float3(1.0, 0.16, 0.62), float3(0.12, 0.78, 1.0), smoothstep(0.08, 0.92, across + u.light.x * 0.28 + (down - 0.5) * 0.12));\n"
"        if (u.paper > 0.5) gas = saturate(mix(float3(luma(gas)), gas, 1.25)) * 0.78;\n"
"        float breath = 0.94 + 0.06 * sin(u.time * 1.9) * sin(u.time * 0.73 + 1.0);\n"
"        float core = smoothstep(0.42, 0.92, r.g);\n"
"        float3 tube = mix(gas * 1.05 + 0.10, mix(gas, float3(1.0), 0.86), core * (1.0 - u.paper));\n"
"        float halo = saturate(pow(r.b, 0.85) * 0.95 + r.g * 0.25) * breath;\n"
"        float3 rgb = tube * a * mix(1.0, breath, 0.5) + gas * halo * (1.0 - a);\n"
"        float w = max(a, halo * mix(0.62, 0.72, u.paper));\n"
"        float2 rim = min(p, u.size - p);\n"
"        float fade = smoothstep(0.0, 6.0, min(rim.x, rim.y));\n"
"        return float4(min(rgb, float3(w)), w) * mix(fade, 1.0, a);\n"
"    }\n"
// Frosted glass: a pane that lets the page through, lit along its rim.
"    case 6: {\n"
"        float grain = noise(p * 2.4) * 0.6 + noise(p * 5.1 + 9.0) * 0.4;\n"
"        float rim = smoothstep(0.05, 0.34, edge);\n"
"        float facing = saturate(0.5 + lit * 1.6);\n"
"        float3 pane = mix(float3(1.0), base, u.ink.a > 0.5 ? 0.0 : 0.45);\n"
"        if (u.paper > 0.5) pane = mix(float3(0.10, 0.12, 0.16), base, 0.35);\n"
"        float beam = exp(-pow((across - down * 0.35 / wide - 0.5 - u.light.x * 0.6) / 0.16, 2.0));\n"
"        cover = a * saturate(0.36 + grain * 0.10 + beam * 0.20 + rim * mix(0.20, 0.62, facing) + u.paper * 0.18);\n"
"        c = mix(pane * 0.92, u.paper > 0.5 ? pane * 0.5 : float3(1.0), rim * facing) + glint * edge * (1.0 - u.paper);\n"
"        break;\n"
"    }\n"
"    case 7: {\n"
"        c = base * (0.78 + lit * 1.05);\n"
// Shade cannot show on black, so a dark picture's lit side carries the relief.
"        c += glint * edge * 1.5 + saturate(lit) * mix(0.62, 0.18, smoothstep(0.0, 0.5, luma(base)));\n"
"        c = mix(c, c + 0.10, exp(-pow((across - 0.5 - u.light.x * 0.5) / 0.3, 2.0)) * (1.0 - u.paper));\n"
"        break;\n"
"    }\n"
"    case 8: {\n"
"        float h = across * 0.92 + down * 0.16 / wide - u.light.x * 0.42 - u.time * 0.025;\n"
"        c = mix(spectrum(h), float3(1.0), 0.14);\n"
"        c = c * (0.94 + lit * 0.45) + glint * edge * 0.5;\n"
"        break;\n"
"    }\n"
"    case 9: {\n"
"        c = base * (0.60 + lit * 0.35);\n"
"        float shine = sparkles(p, 15.0, 0.0, u.time, u.light) + 0.75 * sparkles(p + 5.0, 9.0, 53.0, u.time * 1.3, u.light);\n"
"        float dust = smoothstep(0.90, 1.0, noise(p * 2.7 + u.light * 2.0)) * 0.45;\n"
"        c = mix(c, float3(1.0, 0.985, 0.94), saturate(shine + dust) * mix(1.0, 0.72, u.paper));\n"
"        break;\n"
"    }\n"
// Mother-of-pearl: pale layers folded over one another, each a hair out of step in color.
"    case 10: {\n"
"        float2 q = p * 0.022 + float2(u.time * 0.012, 0.0);\n"
"        float2 fold = float2(cloud(q * 1.7 + 2.0), cloud(q * 1.7 + 9.0));\n"
"        float layer = cloud(q * float2(1.6, 3.4) + fold * 2.6 + u.light * 0.35) * 2.1 + dot(u.light, float2(0.30, 0.22)) + n.y * 0.22;\n"
"        float3 tint = spectrum(layer);\n"
"        tint = mix(float3(luma(tint)), tint, 0.62);\n"
"        float ridge = 0.5 + 0.5 * sin(layer * 25.0);\n"
"        c = mix(float3(0.93, 0.915, 0.90), tint, 0.34) + ridge * ridge * 0.05 + lit * 0.45 + glint * edge * 0.7;\n"
"        break;\n"
"    }\n"
// Liquid glass: a thick, cool pane poured into the shape, bending what lies under it toward its rim, with a caustic
// line where the light gathers inside the bevel and a bright lip on the side facing it.
"    case 11: {\n"
"        float thick = smoothstep(0.10, 0.95, r.g);\n"
"        float2 bend = n.xy * (5.0 + 5.0 * (1.0 - thick)) * texel * 2.0 - u.light * texel * 6.0;\n"
"        float4 seen = art.sample(s, in.uv - bend);\n"
"        float3 under = u.ink.a > 0.5 ? u.ink.rgb : (seen.a > 0.0 ? seen.rgb / seen.a : base);\n"
"        float rim = smoothstep(0.04, 0.40, edge);\n"
"        float facing = saturate(0.5 + lit * 1.8);\n"
"        float phase = r.g * 5.0 + dot(n.xy, u.light) * 2.4 + (across - u.light.x * 0.45) * 1.6 - down * 0.7;\n"
"        float caustic = pow(1.0 - abs(sin(phase * 3.14159)), 8.0) * thick;\n"
"        float lip = pow(saturate(dot(n, halfway)), 80.0) * 1.4 + rim * facing * 0.55;\n"
"        float3 pane = under * 0.40 + float3(0.17, 0.23, 0.30);\n"
"        c = pane + caustic * float3(0.30, 0.36, 0.40) + lip * float3(0.92, 0.97, 1.0) - rim * (1.0 - facing) * 0.12;\n"
"        if (u.paper > 0.5) c = under * 0.22 + float3(0.05, 0.08, 0.12) + caustic * float3(0.10, 0.14, 0.18) + lip * float3(0.24, 0.30, 0.36);\n"
"        cover = a * mix(saturate(0.70 + rim * 0.24 + caustic * 0.06), 0.94, u.paper);\n"
"        break;\n"
"    }\n"
// Brushed titanium: fine streaks along the logo's width, and the long band of light such a grain throws across them.
"    case 12: {\n"
"        float grain = noise(float2(p.x * 0.07, p.y * 3.1)) * 0.6 + noise(float2(p.x * 0.19 + 13.0, p.y * 7.3)) * 0.4;\n"
"        float metal = saturate(0.42 + lit * 0.9 + (grain - 0.5) * 0.30);\n"
"        float3 c0 = mix(float3(0.24, 0.25, 0.28), float3(0.55, 0.545, 0.53), smoothstep(0.0, 0.75, metal));\n"
"        float t = down + n.y * 0.55 - (0.5 + u.light.y * 0.8) + (grain - 0.5) * 0.08;\n"
"        float band = exp(-t * t / 0.018) * (0.45 + 0.55 * exp(-pow(across - 0.5 - u.light.x * 0.75, 2.0) / 0.16));\n"
"        c = mix(c0, float3(0.92, 0.91, 0.88), saturate(band)) * (0.90 + grain * 0.18) + glint * edge * 0.55;\n"
"        break;\n"
"    }\n"
// Prism: the shape's own color through clear glass, its edges splitting the light into a thin spectrum that turns
// with the tilt.
"    case 13: {\n"
"        float2 split = n.xy * texel * (3.0 + 2.0 * length(u.light));\n"
"        float ar = art.sample(s, in.uv + split).a, ab = art.sample(s, in.uv - split).a;\n"
"        float fringe = saturate(edge * 2.6 + abs(ar - ab) * 0.8);\n"
"        float hue = r.g * 1.4 + dot(n.xy, float2(0.55, 0.35)) + across * 0.35 + u.light.x * 0.55 + u.light.y * 0.30 + u.time * 0.02;\n"
"        float3 inside = mix(base, spectrum(hue + 0.5), 0.16) * 0.72;\n"
"        c = mix(inside, spectrum(hue) * 1.05, fringe * 0.9) + float3(ar - ab, 0.0, ab - ar) * 0.25;\n"
"        c += pow(saturate(dot(n, halfway)), 60.0) * 0.8;\n"
"        break;\n"
"    }\n"
"    default: break;\n"
"    }\n"
"    c = saturate(c);\n"
// A material of its own colors is read against white here: less light, more of its color.
"    bool material = u.effect == 2 || u.effect == 3 || u.effect == 4 || u.effect == 8 || u.effect == 10 || u.effect == 12 || u.effect == 13;\n"
"    if (u.paper > 0.5 && material) {\n"
"        float y = luma(c);\n"
"        c = saturate(mix(float3(y), c, 1.45)) * mix(0.86, 0.50, smoothstep(0.30, 1.0, y));\n"
"    }\n"
"    return float4(c * cover, cover);\n"
"}\n";

// What every view shares, made the first time one is about to draw.
static id<MTLDevice> sDevice;
static id<MTLCommandQueue> sQueue;
static id<MTLRenderPipelineState> sPipeline;
static id<MTLSamplerState> sLinear;
static BOOL sFailed;
static NSMutableArray<dispatch_block_t> *sWaiting;

static void finishCompile(id<MTLRenderPipelineState> pipeline, NSError *error) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSArray<dispatch_block_t> *waiting = sWaiting;
        sWaiting = nil;
        sPipeline = pipeline;
        sFailed = !pipeline;
        if (sFailed) SGLog(@"artist logo effect: unavailable, the plain logo stays: %@", SGErrorCode(error) ?: @"no Metal");
        else for (dispatch_block_t ready in waiting) ready();
    });
}

// Calls `ready` on the main thread once the shaders are there, never where they failed.
static void whenReady(dispatch_block_t ready) {
    if (sPipeline) { ready(); return; }
    if (sFailed) return;
    if (sWaiting) { [sWaiting addObject:ready]; return; }
    sWaiting = [NSMutableArray arrayWithObject:ready];
    sDevice = MTLCreateSystemDefaultDevice();
    sQueue = [sDevice newCommandQueue];
    if (!sQueue) { finishCompile(nil, nil); return; }
    MTLSamplerDescriptor *linear = [MTLSamplerDescriptor new];
    linear.minFilter = linear.magFilter = MTLSamplerMinMagFilterLinear;
    sLinear = [sDevice newSamplerStateWithDescriptor:linear];
    id<MTLDevice> device = sDevice;
    [device newLibraryWithSource:kShader options:nil completionHandler:^(id<MTLLibrary> library, NSError *error) {
        if (!library) { finishCompile(nil, error); return; }
        MTLRenderPipelineDescriptor *described = [MTLRenderPipelineDescriptor new];
        described.vertexFunction = [library newFunctionWithName:@"logoVertex"];
        described.fragmentFunction = [library newFunctionWithName:@"logoFragment"];
        described.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        NSError *failure = nil;
        id<MTLRenderPipelineState> pipeline = [device newRenderPipelineStateWithDescriptor:described error:&failure];
        finishCompile(pipeline, failure);
    }];
}

#pragma mark - the picture

// A picture as the shader reads it: itself, and its coverage at three softnesses for the bevel and the glow.
@interface SGRLogoPlate : NSObject
@property (nonatomic, strong) id<MTLTexture> art, relief;
@property (nonatomic) CGSize size;
@end
@implementation SGRLogoPlate
@end

// One pass of a running mean `2 * reach + 1` wide along `count` values `stride` apart, nothing past the ends.
static void meanAlong(const float *from, float *to, size_t count, size_t stride, long reach) {
    float sum = 0, share = 1.0f / (2 * reach + 1);
    for (long i = 0; i <= reach && i < (long)count; i++) sum += from[i * stride];
    for (long i = 0; i < (long)count; i++) {
        to[i * stride] = sum * share;
        if (i + reach + 1 < (long)count) sum += from[(i + reach + 1) * stride];
        if (i - reach >= 0) sum -= from[(i - reach) * stride];
    }
}

// Three means each way, which is a Gaussian of deviation `sigma` pixels to the eye.
static void soften(float *plane, float *scratch, size_t width, size_t height, double sigma) {
    long reach = MAX(1, lround((sqrt(4 * sigma * sigma + 1) - 1) / 2));
    for (int pass = 0; pass < 3; pass++) {
        for (size_t y = 0; y < height; y++) meanAlong(plane + y * width, scratch + y * width, width, 1, reach);
        for (size_t x = 0; x < width; x++) meanAlong(scratch + x, plane + x, height, width, reach);
    }
}

static id<MTLTexture> textureOf(id<MTLDevice> device, MTLPixelFormat format, size_t width, size_t height, const void *bytes, size_t row) {
    MTLTextureDescriptor *described = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format width:width height:height mipmapped:NO];
    described.usage = MTLTextureUsageShaderRead;
    id<MTLTexture> texture = [device newTextureWithDescriptor:described];
    [texture replaceRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0 withBytes:bytes bytesPerRow:row];
    return texture;
}

static SGRLogoPlate *makePlate(id<MTLDevice> device, UIImage *image, CGRect frame, CGRect room, CGSize size, CGFloat scale) {
    size_t width = MIN(kMostPixels, ceil(size.width * scale)), height = MIN(kMostPixels, ceil(size.height * scale)), count = width * height;
    NSMutableData *pixels = [NSMutableData dataWithLength:count * 4];
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(pixels.mutableBytes, width, height, 8, width * 4, rgb,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(rgb);
    if (!context) return nil;
    CGContextTranslateCTM(context, 0, height);
    CGContextScaleCTM(context, width / size.width, -(CGFloat)height / size.height);
    CGContextClipToRect(context, room);
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    UIGraphicsPushContext(context);
    [image drawInRect:frame];
    UIGraphicsPopContext();
    CGContextRelease(context);

    NSMutableData *planes = [NSMutableData dataWithLength:count * 2 * sizeof(float)];
    NSMutableData *relief = [NSMutableData dataWithLength:count * 4 * sizeof(uint16_t)];
    float *plane = planes.mutableBytes, *scratch = plane + count;
    uint16_t *out = relief.mutableBytes;
    const uint8_t *in = pixels.bytes;
    const CGFloat softness[] = {kEdgeSoftness, kBodySoftness, kGlowSoftness};
    for (int k = 0; k < 3; k++) {
        for (size_t i = 0; i < count; i++) plane[i] = in[i * 4 + 3] / 255.0f;
        soften(plane, scratch, width, height, softness[k] * scale);
        for (size_t i = 0; i < count; i++) out[i * 4 + k] = (uint16_t)lroundf(MIN(1, MAX(0, plane[i])) * UINT16_MAX);
    }
    SGRLogoPlate *plate = [SGRLogoPlate new];
    plate.size = size;
    plate.art = textureOf(device, MTLPixelFormatRGBA8Unorm, width, height, pixels.bytes, width * 4);
    plate.relief = textureOf(device, MTLPixelFormatRGBA16Unorm, width, height, relief.bytes, width * 4 * sizeof(uint16_t));
    return plate.art && plate.relief ? plate : nil;
}

#pragma mark - the tilt

// One manager for every logo, running while at least one follows it. The shader player's own (Shared/ShaderPort) belongs
// to its view, which covers the artist's page while it is on.
static CMMotionManager *sMotion;
static NSUInteger sFollowers;

static BOOL tiltAvailable(void) {
    if (!sMotion) sMotion = [CMMotionManager new];
    return sMotion.deviceMotionAvailable;
}

static void followTilt(BOOL follow) {
    if (follow && !sFollowers++) {
        sMotion.deviceMotionUpdateInterval = 1 / kFramesPerSecond;
        [sMotion startDeviceMotionUpdates];
    } else if (!follow && !--sFollowers) [sMotion stopDeviceMotionUpdates];
}

// Gravity along the screen's own width, and into it.
static CGPoint gravityOn(UIInterfaceOrientation orientation, CMAcceleration g) {
    switch (orientation) {
        case UIInterfaceOrientationLandscapeRight: return CGPointMake(-g.y, g.z);
        case UIInterfaceOrientationLandscapeLeft: return CGPointMake(g.y, g.z);
        case UIInterfaceOrientationPortraitUpsideDown: return CGPointMake(-g.x, g.z);
        default: return CGPointMake(g.x, g.z);
    }
}

#pragma mark - the view

@interface SGRLogoEffectView ()
- (void)tick:(CADisplayLink *)link;
@end

// The display link's target, so the link does not keep the view.
@interface SGRLogoEffectTicker : NSObject
@property (nonatomic, weak) SGRLogoEffectView *view;
@end
@implementation SGRLogoEffectTicker
- (void)tick:(CADisplayLink *)link {
    [self.view tick:link];
}
@end

@implementation SGRLogoEffectView {
    UIImage *_image;
    CGRect _frame, _room;
    UIColor *_ink;
    BOOL _paper;
    // The picture asked for, the one being prepared, the one on the plate and the one last drawn, by number.
    NSUInteger _wanted, _preparing, _plated, _presented;
    SGRLogoPlate *_plate;
    CADisplayLink *_link;
    CFTimeInterval _last;
    double _time;
    CGPoint _pose, _drawnPose, _level;
    BOOL _levelled, _following;
    BOOL _awake, _dirty, _resigning;
    BOOL _acquiring, _inFlight;
    NSUInteger _failures;
    NSString *_state;
}

+ (Class)layerClass { return CAMetalLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.opaque = NO;
    _pose = _drawnPose = kStillPose;
    CAMetalLayer *metal = (CAMetalLayer *)self.layer;
    metal.opaque = NO;
    metal.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metal.maximumDrawableCount = 2;
#ifndef SGR_LOGO_EFFECT_PROBE
    metal.framebufferOnly = YES;
#else
    metal.framebufferOnly = NO;
#endif
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    metal.colorspace = rgb;
    CGColorSpaceRelease(rgb);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification,
                                      UIApplicationDidEnterBackgroundNotification])
        [center addObserver:self selector:@selector(appState:) name:name object:nil];
    // The motion setting, power and heat; the first is posted on whatever thread wrote a default.
    for (NSNotificationName name in @[NSUserDefaultsDidChangeNotification, NSProcessInfoPowerStateDidChangeNotification,
                                      NSProcessInfoThermalStateDidChangeNotification, UIAccessibilityReduceMotionStatusDidChangeNotification])
        [center addObserver:self selector:@selector(updateSoon) name:name object:nil];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_link invalidate];
    if (_following) followTilt(NO);
}

- (void)appState:(NSNotification *)note {
    _resigning = ![note.name isEqual:UIApplicationDidBecomeActiveNotification];
    if (!_resigning) _failures = 0;
    [self update];
}

- (void)updateSoon {
    __weak SGRLogoEffectView *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf update]; });
}

- (void)setEffect:(SGRLogoEffect)effect {
    if (_effect == effect) return;
    _effect = effect;
    _failures = 0;
    _state = nil;
    [self redraw];
}

- (void)setShown:(BOOL)shown {
    if (_shown == shown) return;
    _shown = shown;
    if (shown) _failures = 0;
    [self update];
}

- (void)setMoves:(BOOL)moves {
    if (_moves == moves) return;
    _moves = moves;
    [self update];
}

- (void)setTilts:(BOOL)tilts {
    if (_tilts == tilts) return;
    _tilts = tilts;
    [self update];
}

- (void)showImage:(UIImage *)image frame:(CGRect)frame room:(CGRect)room ink:(UIColor *)ink paper:(BOOL)paper {
    CGFloat scale = self.traitCollection.displayScale ?: 1;
    CAMetalLayer *metal = (CAMetalLayer *)self.layer;
    BOOL samePicture = image == _image || (image.CGImage && image.CGImage == _image.CGImage);
    if (!samePicture || !CGRectEqualToRect(frame, _frame) || !CGRectEqualToRect(room, _room) || metal.contentsScale != scale) {
        _image = image;
        _frame = frame;
        _room = room;
        metal.contentsScale = scale;
        _wanted++;
        _failures = 0;
        if (!samePicture) _plate = nil;
    }
    if (_paper != paper || (ink != _ink && ![ink isEqual:_ink])) {
        _ink = ink;
        _paper = paper;
        [self redraw];
    } else [self update];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self update];
}

- (void)redraw {
    _dirty = YES;
    [self update];
}

#pragma mark - when it runs

- (NSString *)blockedBy {
    if (!_shown) return @"hidden";
    if (!self.window) return @"no window";
    if (!_image) return @"no image";
    if (_effect == SGRLogoEffectOff) return @"off";
    if (CGRectIsEmpty(self.bounds)) return @"empty bounds";
    if (_resigning || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return @"inactive";
    if (_failures >= kMostFailures) return @"frame failed";
    if (sFailed) return @"Metal unavailable";
    return nil;
}

- (void)update {
    NSString *blocked = [self blockedBy];
    BOOL may = !blocked;
    // The layer may have lost its picture while it was out of sight.
    if (may && !_awake) _dirty = YES;
    _awake = may;
    if (may) [self prepare];
    BOOL ready = may && _plate;
    BOOL moving = ready && _moves && !SGRReduceMotion();
    BOOL follow = moving && _tilts && tiltAvailable();
    BOOL clock = moving && (follow || SGRLogoEffectDrifts(_effect));
    NSString *state = blocked ?: (!sPipeline ? @"compiling" : _plated != _wanted ? @"preparing" :
        !_plate ? @"texture failed" : clock ? @"moving" : @"still");
    if (_state != state) {
        _state = state;
        if (_drawn && _effect) SGLog(@"artist logo effect: %ld %@", (long)_effect, state);
    }
    if (follow != _following) {
        _following = follow;
        _levelled = NO;
        followTilt(follow);
    }
    if (clock && !_link) {
        SGRLogoEffectTicker *ticker = [SGRLogoEffectTicker new];
        ticker.view = self;
        _last = 0;
        _link = [CADisplayLink displayLinkWithTarget:ticker selector:@selector(tick:)];
        _link.preferredFrameRateRange = CAFrameRateRangeMake(kFramesPerSecond / 2, kFramesPerSecond, kFramesPerSecond);
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    } else if (!clock && _link) {
        [_link invalidate];
        _link = nil;
    }
    if (ready && !clock && _dirty) [self drawFrame];
}

// The shaders and the plate, the first time the view is about to draw a picture.
- (void)prepare {
    if (_plated == _wanted || _preparing == _wanted) return;
    _preparing = _wanted;
    __weak SGRLogoEffectView *weakSelf = self;
    whenReady(^{ [weakSelf preparePlate]; });
}

- (void)preparePlate {
    NSUInteger number = _preparing = _wanted;
    UIImage *image = _image;
    if (!image) return;
    CGRect frame = _frame, room = _room;
    CGSize size = self.bounds.size;
    CGFloat scale = self.layer.contentsScale;
    id<MTLDevice> device = sDevice;
    __weak SGRLogoEffectView *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SGRLogoPlate *plate = makePlate(device, image, frame, room, size, scale);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRLogoEffectView *view = weakSelf;
            if (!view || number != view->_wanted) return;
            view->_plated = number;
            view->_plate = plate;
            [view redraw];
        });
    });
}

- (void)tick:(CADisplayLink *)link {
    if ([self blockedBy] || SGRReduceMotion()) {
        [self update];
        return;
    }
    CFTimeInterval step = _last > 0 ? MIN(kLongestStep, link.timestamp - _last) : 0;
    _last = link.timestamp;
    BOOL drifts = SGRLogoEffectDrifts(_effect);
    if (drifts) _time = fmod(_time + step, kTimeWrap);
    CGPoint aim = _following ? [self tilt:step] : CGPointMake(kDriftReach.x * sin(_time * kDriftSpeed.x), kDriftReach.y * sin(_time * kDriftSpeed.y));
    double near = 1 - exp(-step * kFollow);
    _pose = CGPointMake(_pose.x + (aim.x - _pose.x) * near, _pose.y + (aim.y - _pose.y) * near);
    if (_dirty || drifts || hypot(_pose.x - _drawnPose.x, _pose.y - _drawnPose.y) >= kPoseStep) [self drawFrame];
}

// How far the device is turned from the way it has been held of late, -1 to 1 across and down.
- (CGPoint)tilt:(CFTimeInterval)step {
    CMDeviceMotion *motion = sMotion.deviceMotion;
    if (!motion) return _pose;
    CGPoint now = gravityOn(self.window.windowScene.interfaceOrientation, motion.gravity);
    if (!_levelled) {
        _levelled = YES;
        _level = now;
    }
    double settle = 1 - exp(-step / kLevelSeconds);
    _level = CGPointMake(_level.x + (now.x - _level.x) * settle, _level.y + (now.y - _level.y) * settle);
    CGFloat x = (now.x - _level.x) / kFullTilt, y = (now.y - _level.y) / kFullTilt;
    return CGPointMake(MAX(-1, MIN(1, x)), MAX(-1, MIN(1, y)));
}

#pragma mark - a frame

- (CGSize)drawableSize {
    CGFloat scale = self.layer.contentsScale;
    return CGSizeMake(MIN(kMostPixels, ceil(self.bounds.size.width * scale)), MIN(kMostPixels, ceil(self.bounds.size.height * scale)));
}

// One frame at a time: the drawable waited for off the main thread, encoded and committed on it, where the app's state
// is known.
- (void)drawFrame {
    if (_acquiring || _inFlight) { _dirty = YES; return; }
    CAMetalLayer *metal = (CAMetalLayer *)self.layer;
    CGSize size = [self drawableSize];
    if (metal.device != sDevice) metal.device = sDevice;
    if (!CGSizeEqualToSize(metal.drawableSize, size)) metal.drawableSize = size;
    _acquiring = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
        id<CAMetalDrawable> output = [metal nextDrawable];
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_acquiring = NO;
            if ([self blockedBy] || !self->_plate) return;
            CGSize now = [self drawableSize];
            if (output && (output.texture.width != (NSUInteger)now.width || output.texture.height != (NSUInteger)now.height)) {
                if (!CGSizeEqualToSize(size, now)) [self redraw];
                else [self failed:@"drawable size mismatch"];
                return;
            }
            if (!output) [self failed:@"no drawable"];
            else if (![self encode:output]) [self failed:@"no encoder"];
        });
    });
}

- (void)failed:(NSString *)reason {
    if (++_failures < kMostFailures) { [self redraw]; return; }
    SGLog(@"artist logo effect: no frame after %d tries: %@", kMostFailures, reason);
    [self update];
}

- (BOOL)encode:(id<CAMetalDrawable>)output {
    id<MTLCommandBuffer> buffer = [sQueue commandBuffer];
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = output.texture;
    pass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> encoder = [buffer renderCommandEncoderWithDescriptor:pass];
    if (!encoder) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [[_ink resolvedColorWithTraitCollection:self.traitCollection] getRed:&r green:&g blue:&b alpha:&a];
    EffectUniforms uniforms = {
        .ink = simd_make_float4(r, g, b, _ink ? 1 : 0),
        .size = simd_make_float2(_plate.size.width, _plate.size.height),
        .light = simd_make_float2(_pose.x, _pose.y),
        .time = (float)_time,
        .effect = (int)_effect,
        .paper = _paper ? 1 : 0,
    };
    [encoder setRenderPipelineState:sPipeline];
    [encoder setFragmentBytes:&uniforms length:sizeof(uniforms) atIndex:0];
    [encoder setFragmentTexture:_plate.art atIndex:0];
    [encoder setFragmentTexture:_plate.relief atIndex:1];
    [encoder setFragmentSamplerState:sLinear atIndex:0];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];
#ifdef SGR_LOGO_EFFECT_PROBE
    extern void SGRProbeLogoFrame(SGRLogoEffectView *view, id<MTLTexture> texture, id<MTLCommandBuffer> buffer);
    SGRProbeLogoFrame(self, output.texture, buffer);
#endif
    NSUInteger number = _plated;
    __weak SGRLogoEffectView *weakSelf = self;
    [buffer addCompletedHandler:^(id<MTLCommandBuffer> done) {
        NSString *failure = done.status == MTLCommandBufferStatusCompleted ? nil : (SGErrorCode(done.error) ?: @"command failed");
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf finished:number failure:failure]; });
    }];
    [buffer presentDrawable:output];
    [buffer commit];
    _inFlight = YES;
    _dirty = NO;
    _drawnPose = _pose;
    return YES;
}

- (void)finished:(NSUInteger)number failure:(NSString *)failure {
    _inFlight = NO;
    if (failure) { [self failed:failure]; return; }
    _failures = 0;
    if (number == _wanted && _presented != number) {
        _presented = number;
        if (_drawn) _drawn();
    }
    if (_dirty) [self update];
}
@end
