#include "TabScene.metalh"

// One reflection across both pieces of glass. The store selects the
// matching path before compilation. All distances are in screen points.
float filmReflection(Scene s) {
    float x = s.p.x, y = s.p.y, d = s.edge;
    float t = s.time + 7.0f*s.song;
    float u = x/s.size.x;
#if defined(FILM_TheSignal)
    // A searchlight pivots below the glass. Bass widens the shaft.
    float angle = sin(t*0.68f);
    float beam = x - 0.5f*s.size.x - (0.39f*s.size.x+0.34f*y)*angle;
    float width = 9.0f+0.16f*y+7.0f*s.low;
    return 0.81f*soft(beam/width) + 0.42f*soft((beam+width*0.68f)/2.6f);
#elif defined(FILM_AfterHours)
    // Two bent neon tubes passing in the window.
    float tube = x+0.45f*y+34.0f*t;
    float a = (fract(tube/186.0f)-0.5f)*186.0f;
    return soft(a/5.0f)+0.66f*soft((a-11.0f)/2.1f);
#elif defined(FILM_LastRide)
    // Passing headlamps drag a pair of long streaks.
    float lane = fract((x-72.0f*t-0.7f*y)/202.0f);
    return soft((lane-0.68f)/0.041f)+0.62f*soft((lane-0.58f)/0.033f)+
           0.42f*soft((lane-0.51f)/0.17f);
#elif defined(FILM_NightWatch)
    // Harbor lights break into short horizontal rows on the water.
    float water = x+6.0f*sin(y*1.41f+t*1.8f)+11.0f*t;
    return soft(sin(water*0.039f)*4.4f)*(0.65f+0.35f*sin(y*1.76f-t*2.3f));
#elif defined(FILM_TwistContest)
    // The two pools of dance-floor light trade places.
    float center = 0.5f+0.09f*sin(t*0.76f);
    float stepX = 0.26f*sin(t*1.5f+0.008f*y);
    return soft((u-center-stepX)/0.041f)+0.83f*soft((u-center+stepX)/0.058f);
#elif defined(FILM_BlueSession)
    // Slatted light drifts across the pane in syncopated groups.
    float bar = (fract((x-0.51f*y-21.0f*t)/151.0f)-0.5f)*151.0f;
    return soft((bar+19.0f)/3.0f)+0.6f*soft(bar/2.0f)+soft((bar-10.0f)/(4.0f+s.low*4.0f));
#elif defined(FILM_Blackout)
    // A bank of indicator lights gradually returns to power.
    float cell = floor(x/14.0f);
    float gate = smoothstep(0.24f,0.91f,sin(cell*0.59f-1.9f*t+0.013f*y));
    return gate*(1.0f-smoothstep(3.4f,6.9f,abs(x-14.0f*cell-7.0f)));
#elif defined(FILM_OctoberFlight)
    // Lunar glint with a trailing line of vapor.
    float flight = fract((x-36.0f*t+0.32f*y)/(s.size.x+96.0f))-0.5f;
    return soft(flight*38.0f)+0.54f*soft((flight+0.12f)*8.8f)*soft((d-3.0f)/1.2f);
#elif defined(FILM_SixthStation)
    // Train windows slide over a second, slower reflection.
    float car = x+48.0f*t+2.0f*sin(y*1.2f+t);
    float pane = abs(fract(car/43.0f)-0.5f);
    return (1.0f-smoothstep(0.11f,0.22f,pane))*(0.54f+0.4f*cos(0.024f*x+0.65f*t));
#elif defined(FILM_JellyfishJam)
    // Curved bands of light refracted through moving water.
    float pool = sin(x*0.047f+0.42f*sin(t+y*0.085f))+0.72f*cos(t*1.4f+0.073f*y-x*0.014f);
    return soft(pool*5.8f);
#elif defined(FILM_WingsOfLight)
    float span = abs(x-s.x)-28.0f-0.78f*y-14.0f*sin(1.6f*t)-s.low*14.0f;
    return soft(span/8.0f)+0.63f*soft((span-17.0f)/3.0f);
#elif defined(FILM_Wildfire)
    // Small coals lift from the lip of the glass at different rates.
    float cell = floor(x/38.0f);
    float a = seed(cell+2.0f);
    float lift = fract(t*(0.22f+0.24f*a)+a);
    float dx = x-38.0f*cell-19.0f-8.0f*sin(t+a*6.28f);
    return soft(dx/3.2f)*soft((d-12.0f*lift)/3.1f)*(1.0f-lift)*2.1f;
#elif defined(FILM_LastFloor)
    // Paired sconces move out from a corridor's vanishing point.
    float depth = sqrt(abs(x-s.x)/s.size.x+0.006f);
    return soft(4.3f*sin(15.0f*depth-t*1.6f-0.017f*y));
#elif defined(FILM_Caravan)
    // A brush rolls across a cymbal, catching the grooves.
    float sweep = x-s.x-0.35f*s.size.x*sin(t*1.63f);
    return soft(sweep/51.0f)*(0.47f+0.53f*soft(2.4f*sin(x*0.44f+t*3.0f)));
#elif defined(FILM_TimeSignal)
    float rail = fract((x-86.0f*t)/231.0f);
    float track = soft((d-2.0f)/1.4f)+0.63f*soft((d-6.0f)/1.5f);
    return track*(soft((rail-0.64f)/0.029f)+0.61f*soft((rail-0.53f)/0.14f));
#elif defined(FILM_Arrakis)
    // Wind moves two dune ridges at different depths.
    float dune = 5.1f+2.6f*sin(x*0.029f-t*0.86f)+1.2f*cos(x*0.061f+t*1.12f);
    return soft((d-dune)/1.32f)+0.43f*soft((d-9.0f-3.1f*sin(0.022f*x-t*0.52f))/2.1f);
#elif defined(FILM_Totem)
    // A wobbling ellipse seen edge-on.
    float radius = 31.0f+18.0f*cos(t*2.4f);
    float axis = x-s.x-0.24f*s.size.x*sin(t*0.77f)-0.19f*y;
    return soft((abs(axis)-radius)/4.3f);
#else
#error Missing Cinema reflection
#endif
}

fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Scene s = tabScene(pos,f);
    if (s.visibility <= 0.0f) return float4(0.0f);
    float rim = soft((s.edge-2.4f)/4.3f);
    float lens = s.light*soft((s.p.x-s.x)/s.reach);
    float tap = 0.67f*wake(s)+lens*(0.36f*s.pulse+0.52f*s.arrival);
    float audio = 0.53f*s.wave+0.37f*s.hit*lens;
    float path = filmReflection(s)*(0.72f+0.24f*s.low+0.16f*s.high);
    float light = path+tap+audio+0.14f*lens;
    // The shared host limits the entire layer. Keep the middle of the
    // glass clear even where a beat, a tap and a reflection coincide.
    float alpha = saturate(light*f.paramSlots.x)*(0.08f+0.92f*rim)*s.visibility;
    float3 ink = mix(FILM_INK,mix(s.secondary,s.primary,lens),0.14f+0.15f*s.hit);
    return float4(ink*alpha,alpha);
}
