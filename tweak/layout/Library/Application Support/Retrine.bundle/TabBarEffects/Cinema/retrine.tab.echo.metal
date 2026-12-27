#include "TabScene.metalh"

// The selected tab is the only emitter, including during a paused preview.
fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float2 q = s.p-float2(s.x,s.rowY);
    float radius = length(q);
    float preview = (1.0f-saturate(f.playing))*soft((radius-18.0f-fract(s.time*0.78f)*s.size.x)/7.0f);
    float edge = soft((s.edge-1.0f)/1.55f);
    float source = soft((radius-(0.35f+0.11f*s.hit)*s.rowHeight)/7.2f)*s.light;
    float beat = s.hit+0.54f*s.low;
    float ring = max(s.wave,preview);
    float3 ink = mix(s.primary,s.secondary,smoothstep(12.0f,185.0f,radius));
    ink += ring*edge*(0.19f+0.32f*s.high)+source*0.09f;
    float wave = (0.34f+0.53f*edge+0.19f*beat)*ring;
    float flash = soft((radius-24.0f-68.0f*(1.0f-s.pulse))/5.0f)*s.pulse;
    float alpha = wave+source*(0.19f+0.65f*beat+0.48f*source*source)+flash*0.73f+edge*wake(s);
    return finish(s,ink,alpha,f.paramSlots.x);
}
