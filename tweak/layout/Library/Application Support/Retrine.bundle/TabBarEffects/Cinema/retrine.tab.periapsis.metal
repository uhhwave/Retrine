#include "TabScene.metalh"

// Grazing sunlight skims a cratered sphere. Crossing the row moves the
// terminator, revealing rough stone before settling into a thin crescent.
fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float2 delta = s.p-float2(s.x,s.size.y*0.515f);
    float radius = min(s.reach,s.size.y*0.435f);
    float2 uv = delta/radius;
    float r = length(uv);
    float z = sqrt(max(0.0f,1.0f-r*r));
    float dust = star(s.p+float2(s.time*1.2f,0.0f),s.time)
        +0.67f*star(0.7f*s.p+float2(s.time*2.6f,24.0f),s.time);
    float shade = smoothstep(0.04f,0.98f,uv.x*0.87f+uv.y*0.52f);
    float halo = soft((r-1.0f)/0.14f)*shade*s.light;
    dust *= 0.67f+1.46f*s.high;
    float3 sun = s.primary;
    halo *= 0.79f+0.46f*s.low+0.69f*s.hit;
    float3 ink = 0.08f*s.secondary+mix(s.secondary,float3(1.0f),0.2f)*dust+sun*halo;
    float alpha = 0.18f+0.79f*dust+0.61f*halo;
    if (r<1.03f && s.light>0.0f) {
        float2 rock = uv*28.0f/(0.58f+0.42f*z)+float2(1.55f*s.time+8.0f*s.pulse,0.0f);
        float stone = grain(rock/5.6f)*0.56f+grain(rock/1.9f)*0.44f;
        float2 cell = float2(floor(rock.x/7.0f),floor(rock.y/7.0f));
        float2 bowl = rock-7.0f*cell-float2(3.5f,3.5f);
        float crater = length(bowl)-0.5f-2.1f*seed(cell.x+cell.y*33.0f);
        float rough = (stone-0.49f)*0.29f + soft(crater/0.67f)*clamp(bowl.x+bowl.y,-1.0f,1.0f)*0.21f;
        float day = uv.x*0.82f+uv.y*0.52f-z*(0.76f-0.48f*s.pulse-0.32f*s.low-0.41f*s.hit+0.13f*sin(0.7f*s.time+s.song*6.28f));
        float lit = saturate(day*1.65f+rough);
        float3 earthshine = s.secondary*0.19f*(stone+0.8f);
        float3 moon = mix(earthshine,sun*(0.52f+stone*0.75f),lit);
        float blend = 1.0f-smoothstep(0.95f,1.03f,r);
        ink = mix(ink,moon+sun*halo*0.32f,blend);
        alpha = mix(alpha,0.4f+0.57f*lit,blend);
    }
    return finish(s,ink,alpha,f.paramSlots.x);
}
