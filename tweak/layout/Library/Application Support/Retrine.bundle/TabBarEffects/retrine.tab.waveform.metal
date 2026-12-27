fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]],
                               texture2d<float> cloverSoundTexture [[texture(3)]]) {
    Pane pane = paneAt(pos,f);
    bool behind = pane.plane == 0;
    if (behind ? pane.index == 2 : pane.clip <= 0.f) return float4(0.f);
    float band = min(9.f,pane.size.y*.155f);
    bool paired = f.miniRect.z>0;
    if (pane.plane == 1 && !paired && pane.local.y>=band) return float4(0.f);
    constexpr sampler sampleWave(coord::normalized,filter::linear,address::clamp_to_edge);
    float u = saturate((pane.screen.x-pane.span.x)/pane.span.z);
    float wave = cloverSoundTexture.sample(sampleWave,float2(u,.75f),level(0.f)).r;
    float2 q = pane.screen-pane.center;
    float dx = (paired ? length(q) : abs(q.x))-f.railSelection.z*310.f;
    float pulse = sin(dx*.18f)*(1.f-smoothstep(0.f,56.f,abs(dx)));
    float near = soft((pane.screen.x-f.railPress.x)/22.f)*pressHeld(f);
    float signal = clamp(wave*f.playing*(1.5f+1.1f*f.beat)*(1.f-.4f*f.railFold)+pulse+.7f*near,-1.f,1.f);
    float3 ink = mix(mix(f.color0.rgb,f.color1.rgb,u),f.paramSlots.rgb,.08f);
    float alpha;
    if (behind) {
        alpha = aura(pane,15.f)*(.07f+.35f*abs(signal)+.25f*f.beat*f.playing+.3f*pressSpot(pane.screen,f,36.f));
        alpha = min(planeCap(pane,.55f),alpha);
    } else if (pane.plane == 1) {
        float y = band*(.49f+.41f*signal*f.paramSlots.w);
        float dist = abs(pane.local.y-y);
        float trace = 1.f-smoothstep(.3f,1.55f,dist);
        float glow = 1.f-smoothstep(0.f,4.6f,dist);
        float taper = smoothstep(0.f,1.2f,band-pane.local.y);
        alpha = pane.mini ? 0.f : (.62f*trace+glow*(.18f+.16f*f.level+.57f*f.beat+.3f*near))*taper;
        if (paired) {
            float crest = beatFront(length(q)+signal*band,12.f,pane.span.z,f)+.6f*abs(pulse);
            alpha += crest*(.09f+.68f*(1.f-smoothstep(1.f,14.f,pane.edge)));
        }
        alpha = saturate(alpha)*pane.clip;
        ink = mix(ink,float3(1.f),.36f*abs(signal)*trace);
    } else {
        float bevel = 1.f-smoothstep(1.f,11.f,pane.edge);
        float tap = pressRing(pane.screen,f,180.f,1.7f);
        alpha = rimLine(pane)*(.1f+.55f*abs(signal)+.4f*f.beat*f.playing)+.55f*tap*(.4f+.6f*bevel);
        alpha = min(planeCap(pane,.75f),alpha)*pane.clip;
        ink = mix(ink,float3(1.f),.5f);
    }
    return float4(ink*alpha,alpha);
}
