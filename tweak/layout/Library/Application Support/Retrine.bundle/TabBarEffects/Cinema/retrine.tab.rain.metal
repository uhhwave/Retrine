#include "TabScene.metalh"

// Smoked CRT face. The scan head reads each column it crosses, leaving
// a short green phosphor afterimage. The chosen key stays readable.
fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float2 p = s.p;
    float t = s.time;
    float dx = (p.x-s.x)/s.reach;
    float clear = wiped(s);
    float sweep = wake(s);
    float col = floor(p.x/7.0f), row = floor(p.y/9.0f);
    float u = floor((p.x-7.0f*col)/1.7f), v = floor((p.y-9.0f*row)/1.54f);
    float flow = (0.27f+0.28f*seed(col+17.0f))*t;
    float tail = fract(p.y/103.0f+flow+seed(col+3.0f)+s.song);
    float front = soft((tail-0.05f)/0.05f);
    float code = col*13.0f+row*7.0f+floor(flow*5.2f)+floor(4.0f*sweep);
    float bit = step(0.47f,seed(code+v*19.0f+u*5.0f));
    float glyph = u<3.0f && v<5.0f ? bit : 0.0f;
    float stripe = 0.85f+0.15f*sin(3.14f*p.y);
    float lens = soft((p.y-s.size.y+5.0f+0.00029f*(p.x-124.0f)*(p.x-124.0f))/3.0f);
    float signal = (1.0f-smoothstep(0.03f,0.71f,tail))*(0.43f+0.45f*soft((abs(dx)-1.0f)/0.43f));
    float value = glyph*(front*0.56f+signal+0.68f*sweep)*stripe;
    float3 mint = mix(s.primary,s.secondary,front);
    value += glyph*(0.76f*s.hit+0.52f*s.high+0.68f*s.wave)+0.24f*s.low*front;
    float caret = soft((p.y-4.4f)/1.15f)*(1.0f-smoothstep(0.09f,0.15f,abs(dx)));
    float3 ink = 0.065f*s.primary+mint*(value+0.11f*signal);
    ink = mix(ink,0.086f*s.primary,clear);
    ink += (s.secondary+0.14f)*lens*0.26f;
    ink += mint*caret*(0.68f+0.32f*sin(4.7f*t))*s.light;
    return finish(s,ink,0.19f+0.39f*value+0.23f*lens+0.65f*caret,f.paramSlots.x);
}
