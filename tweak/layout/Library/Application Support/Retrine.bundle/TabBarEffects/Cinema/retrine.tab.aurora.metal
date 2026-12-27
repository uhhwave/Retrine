#include "TabScene.metalh"

// Frost grows inward from the cold rim. A warm finger clears it, leaving
// a feathered edge over slow curtains of light and drifting spindrift.
fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float2 p = s.p;
    float t = s.time, dry = wiped(s);
    float2 ice = p+float2(1.2f*sin(0.21f*p.y),1.7f*sin(0.19f*p.x));
    float grainy = grain(ice/4.2f);
    float fern = grain(float2(ice.x+0.54f*ice.y,ice.y*0.25f)/2.0f);
    float shore = 8.0f+6.5f*sin(0.067f*p.x)+7.0f*grain(p/15.0f);
    float frost = 1.0f-smoothstep(0.0f,shore,s.edge+5.0f*(grainy-0.6f));
    frost = saturate(frost+0.66f*fern*grainy)*(1.0f-dry);
    float crystals = smoothstep(0.41f,0.81f,fern*0.55f+grainy*0.45f);
    float curtain = p.x*0.049f+0.15f*sin(p.x*0.18f+t*0.92f)+t*0.48f+s.song*6.28f;
    float y = p.y/s.size.y-0.51f-0.17f*sin(curtain)-0.105f*s.hit-0.08f*s.wave;
    float light = soft(y*5.1f)*(0.77f+0.23f*sin(curtain*4.0f+t));
    float3 color = mix(s.primary,s.secondary,smoothstep(0.0f,0.31f,y));
    float3 iceSky = s.secondary*0.09f+color*light*(0.76f+0.88f*s.low+0.42f*s.hit);
    float3 ink = mix(iceSky,mix(s.secondary,float3(1.0f),0.35f)+0.14f*crystals,frost*(0.35f+0.64f*crystals));
    float2 wind = float2(-6.5f*t-2.5f*sin(t),8.8f*t);
    float snow = star(p+wind,t)+0.65f*star(1.4f*p+wind*0.47f,t*0.64f);
    snow *= 0.7f+1.4f*s.high;
    float alpha = 0.10f+0.23f*light+frost*0.52f+0.74f*snow;
    return finish(s,ink+snow,alpha*(1.0f-0.78f*dry),f.paramSlots.x);
}
