#include "TabScene.metalh"

// Warm light through a dusty windscreen. Steer the road towards the
// tapped destination. The near lane markers pass faster than the far ones.
fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float x = s.p.x, y = s.p.y, t = s.time;
    float dx = x-s.x, h = s.size.y, horizon = 0.42f*h;
    float sun = length(float2(dx,y-horizon-9.0f));
    float heat = soft(sun/34.0f)*s.light;
    float3 gold = s.primary, sand = s.secondary*0.59f;
    float3 ink = mix(gold,s.secondary*0.44f,smoothstep(horizon,h,y));
    float motes = star(s.p+float2(0.9f*t,0.0f),0.47f*t);
    float ridge = grain(float2(x*0.048f+t*0.086f,1.0f));
    float bluff = smoothstep(0.45f,0.7f,ridge);
    float alpha = 0.22f+0.26f*heat;
    if (y < horizon+bluff*9.0f+ridge*4.0f) ink = sand*0.54f;
    if (y < horizon) {
        float depth = saturate((horizon-y)/horizon);
        float z = 1.0f/(depth+0.09f);
        float bend = (s.lag-s.x)*0.53f*depth+sin(0.68f*t+depth*1.7f)*9.0f*depth;
        float road = (dx-bend)*z;
        float grainy = grain(float2(road*0.31f,z*18.0f-t*14.0f));
        float asphalt = 1.0f-smoothstep(59.0f,63.0f,abs(road));
        float shoulder = soft((abs(road)-54.0f)/2.5f);
        float center = soft(road/2.4f)*smoothstep(0.08f,0.18f,fract(z*1.65f+t*1.7f));
        float paint = shoulder+center*0.85f;
        ink = mix(sand*(grainy*0.47f+0.37f),float3(0.078f,0.072f,0.095f)+0.08f*grainy,asphalt);
        ink += mix(s.secondary,float3(1.0f),0.23f)*paint*(0.69f+0.68f*s.hit+0.62f*s.high);
        alpha = 0.25f+0.19f*asphalt+0.51f*paint;
    }
    float glare = soft((y-horizon-9.0f)/(3.1f+3.4f*s.hit))*soft(dx/73.0f)*s.light;
    ink += gold*(heat*0.67f+glare*(0.29f+s.arrival+0.76f*s.low)+motes*0.74f);
    return finish(s,ink,alpha+0.36f*glare+0.3f*motes,f.paramSlots.x);
}
