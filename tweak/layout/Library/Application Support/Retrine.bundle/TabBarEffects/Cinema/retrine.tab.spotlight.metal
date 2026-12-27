#include "TabScene.metalh"

// Pull the film through a warm gate. Sprockets, scratches and the frame
// boundary all travel together, then the shutter opens on the chosen tab.
fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float h = s.size.y, y = s.p.y, dx = s.p.x-s.x;
    float t = s.time;
    float pitch = max(s.reach*2.13f,45.0f);
    float gate = abs(fract(dx/pitch+0.5f)-0.5f)*pitch;
    float top = min(y,h-y);
    float hole = abs(fract(dx*8.0f/pitch+0.5f)-0.5f)*pitch/8.0f;
    float2 d = abs(float2(hole,top-3.35f))-float2(2.09f,0.74f);
    float window = 1.0f-smoothstep(0.4f,1.0f,length(max(d,0.0f)));
    float border = 1.0f-smoothstep(6.1f,7.0f,top);
    float frame = smoothstep(pitch*0.5f-2.8f,pitch*0.5f-0.5f,gate);
    float shutter = 1.0f-0.84f*smoothstep(3.0f,35.0f,abs(s.x-s.lag));
    float lamp = (1.0f-smoothstep(0.37f,0.55f,abs(dx)/pitch))*shutter*s.light;
    float2 dustPos = float2(dx+t*2.1f,y-t*5.6f);
    float dust = star(dustPos,t);
    float scratch = soft((fract((dx+t*0.33f)/51.0f)-0.5f)*86.0f)*0.15f;
    float beam = soft(dx/(11.0f+(h-y)*0.55f+13.0f*s.hit))*(0.32f+0.61f*soft((h-y)/17.0f));
    float3 amber = mix(s.primary,s.secondary,0.46f*beam);
    float3 ink = float3(0.05f,0.027f,0.018f);
    ink += amber*lamp*(beam+0.08f+s.arrival*0.42f+0.38f*s.low+0.27f*s.hit+0.033f*sin(t*12.0f));
    ink += (dust+scratch)*(0.21f+lamp+1.3f*s.high);
    float mat = max(border,frame);
    ink = mix(ink,float3(0.032f,0.018f,0.014f),mat);
    ink += window*amber*(0.44f+0.57f*lamp+0.54f*s.wave);
    return finish(s,ink,0.15f+mat*0.41f+lamp*(0.29f+0.27f*beam)+0.27f*window+0.37f*dust,f.paramSlots.x);
}
