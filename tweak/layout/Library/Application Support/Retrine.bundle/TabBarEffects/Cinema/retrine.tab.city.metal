#include "TabScene.metalh"

// Distant traffic is out of focus. Close droplets invert those lights,
// catch the street lamps and cast a narrow shadow on the inside of the pane.
float lamp(float2 p, float r) {
    return 0.74f*(1.0f-smoothstep(0.58f*r,1.32f*r,length(p)))+0.26f*soft(length(p)/(1.8f*r));
}

float3 traffic(float2 p, float t, Scene s) {
    float road = 22.0f+4.0f*sin(0.032f*p.x);
    float x = p.x + 32.0f*t;
    float id = floor(x/107.0f);
    float2 tail = float2(abs(x-107.0f*id-53.5f)-10.0f,p.y-road-13.0f*seed(id+9.0f));
    float2 cab = float2(abs(fract((p.x-53.0f*t)/169.0f)-0.5f)*169.0f-8.0f,p.y-road+3.0f);
    float post = floor((p.x+t*12.0f)/64.0f);
    float2 light = float2(p.x+t*12.0f-64.0f*post-25.0f,p.y-42.0f-14.0f*seed(post+6.0f));
    float3 bulbs = mix(s.primary,s.secondary,seed(post+42.0f));
    float3 color = s.primary*0.073f+bulbs*lamp(light,5.4f+2.8f*s.hit)*(0.74f+0.64f*s.low);
    color += s.primary*lamp(tail,4.7f+3.1f*s.hit)*(0.66f+0.34f*s.hit);
    color += (s.secondary+0.16f)*lamp(cab,6.0f)*(0.72f+0.46f*s.hit);
    return color;
}

// Headlights sweep across the wet glass in the direction of travel.
// On arrival the brake lights bloom, then settle to two tail lamps.
float3 car(Scene s, float2 p) {
    float dx = p.x-s.x;
    float dir = clamp((s.x-s.lag)/19.0f,-1.0f,1.0f);
    float beam = soft((p.y-0.58f*s.size.y-0.1f*dir*dx)/8.5f);
    float light = beam*soft((dx-19.0f*dir)/27.0f)*abs(dir);
    float2 tail = float2(abs(dx)-s.reach*0.69f,p.y-8.0f);
    float brake = lamp(tail,3.4f+2.6f*s.arrival);
    float shine = soft(tail.x/3.8f)*soft((tail.y+5.0f)/5.0f);
    return s.light*(mix(s.secondary,float3(1.0f),0.32f)*light +
        s.primary*(brake+0.56f*shine)*(0.48f+1.3f*s.arrival+0.86f*s.hit));
}

// Independent pinning sites on two scales. Only a fraction of sites
// nucleate. The second population clusters in damp patches of the pane.
float2 pinned(float2 p, float scale, float salt, float damp) {
    float2 uv = (p+float2(0.38f*p.y,0.07f*p.x))/scale;
    float2 cell = float2(floor(uv.x),floor(uv.y));
    float id = cell.x+cell.y*59.0f+salt;
    if (seed(id+11.0f)>damp) return float2(9.0f,9.0f);
    float size = seed(id+51.0f);
    float r = 0.59f+scale*0.133f*size*size;
    float2 center = float2(seed(id+28.0f),seed(id+19.0f))*0.56f+0.22f;
    float2 q = (uv-cell-center)*scale/r;
    q.x -= 0.32f*q.y;
    q.y *= 0.76f+0.34f*seed(id+7.0f);
    return q;
}

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos, f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float2 p = s.p;
    float t = s.time, dry = wiped(s);
    float mist = grain(p/16.0f);
    float2 bead = pinned(p,13.7f,12.0f,0.29f+0.57f*mist);
    float2 fine = pinned(p,5.4f,73.0f,0.8f*mist*mist);
    if (length(fine)<length(bead)) bead = fine;

    // Gravity draws a wet channel. At its head the meniscus hangs, takes
    // up smaller drops and stretches into a neck as it breaks loose.
    float2 drop = float2(9.0f,9.0f);
    float trail = 0.0f;
    for (int i=0; i<2; ++i) {
        float offset = p.x+float(i)*29.0f;
        float col = floor(offset/64.0f);
        float id = col+34.0f*float(i)+7.0f;
        float key = seed(id);
        float fall = t*(0.14f+0.17f*key)+4.0f*key+s.song;
        float phase = fract(fall);
        float travel = phase-0.103f*sin(phase*6.2832f)-0.024f*sin(phase*12.5664f);
        float head = (1.0f-travel)*(s.size.y+18.0f)-9.0f;
        float dy = p.y-head;
        float path = offset-col*64.0f-13.0f-38.0f*seed(id+13.0f);
        path -= sin(0.093f*p.y+id)*1.6f+0.67f*sin(p.y*0.26f+id*2.0f);
        float mass = (1.5f+key*1.8f)*(0.78f+0.61f*phase);
        float speed = 1.0f-cos(phase*6.2832f);
        float2 q = float2(path,dy*(dy>0.0f ? 0.84f-speed*0.19f : 1.0f))/mass;
        q.x *= 1.0f+0.34f*saturate(q.y);
        if (length(q)<length(drop)) drop = q;
        float run = smoothstep(0.0f,5.0f,dy)*soft(dy/27.0f)*(1.0f-smoothstep(0.84f,1.0f,phase));
        trail = max(trail,run*soft(path/(1.4f+0.83f*mist)));
    }
    bead *= 1.0f+trail*5.0f;
    float a = length(drop), b = length(bead);
    float bridge = saturate(1.0f-abs(a-b)*1.6f);
    float2 normal = mix(drop,bead,smoothstep(-0.34f,0.34f,a-b));
    float r = min(a,b)-0.15f*bridge*bridge;
    float3 signal = car(s,p);
    float3 back = traffic(p,t,s)+signal;
    float strength = max(back.r,max(back.g,back.b));
    float3 ink = back+(s.secondary*0.18f+0.06f)*mist;
    float alpha = (0.16f+0.37f*strength+0.04f*mist)*(1.0f-0.91f*dry);
    ink += trail*(0.14f+0.43f*back);
    alpha += 0.26f*trail;
    if (r < 1.33f && dry < 0.99f) {
        float lens = (1.0f-smoothstep(0.77f,1.22f,r))*(1.0f-dry);
        float2 refracted = p-normal*(12.0f+8.0f*saturate(r));
        float3 inside = traffic(refracted,t,s)+car(s,refracted);
        float glint = soft(length(normal-float2(-0.28f,0.53f))/0.22f);
        float rim = soft((r-0.76f)/0.16f)*saturate(-normal.y+0.12f);
        float3 water = inside*(0.71f+0.24f*s.low)+mix(s.secondary,float3(1.0f),0.43f)*
            (glint*(1.18f+1.5f*s.high)+rim*(0.63f+0.62f*s.wave));
        ink = mix(ink*0.46f,water,lens);
        alpha = max(alpha,0.93f*lens);
    }
    float lamps = max(signal.g,max(signal.r,signal.b));
    return finish(s,ink,alpha*(1.0f-0.73f*dry)+lamps*0.54f,f.paramSlots.x);
}
