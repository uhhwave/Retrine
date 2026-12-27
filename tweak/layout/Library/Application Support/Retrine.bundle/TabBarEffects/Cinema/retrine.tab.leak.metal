#include "TabScene.metalh"

// Two shafts of album light pass through a moving slit. Bass opens
// the aperture and the short treble transients catch the bevel.
fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float x = s.p.x, y = s.p.y;
    float beam = s.size.x*(0.5f+0.44f*sin(s.time*0.91f+s.song*6.28f));
    float bend = 0.31f*(y-0.5f*s.size.y);
    float a = x-beam-bend;
    float b = x-s.x+0.17f*bend;
    float aperture = 7.0f+15.0f*s.low+20.0f*s.hit;
    float ray = soft(a/aperture);
    float caustic = soft((a-5.0f)/2.1f)+0.56f*soft((a+10.0f)/1.5f);
    float lens = soft(b/s.reach)*s.light;
    float bevel = soft((s.edge-1.7f)/1.7f);
    float edge = soft(s.edge/9.0f);
    float3 ink = mix(s.secondary,s.primary,lens);
    ink += (0.24f+0.46f*s.high)*caustic+bevel*0.45f;
    float alpha = ray*(0.24f+0.53f*edge)+caustic*(0.09f+0.47f*bevel);
    alpha += lens*(0.11f+edge*(0.46f+s.arrival)+bevel*(0.34f+s.hit))+wake(s)*bevel;
    return finish(s,ink,alpha,f.paramSlots.x);
}
