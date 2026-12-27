fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Pane pane = paneAt(pos,f);
    bool behind = pane.plane == 0;
    if (behind ? pane.index == 2 : pane.clip <= 0.f) return float4(0.f);
    float2 span = pane.span.zw, local = pane.screen-pane.span.xy;
    float rim = 1.f-smoothstep(.8f,3.f,pane.edge);
    float bevel = 1.f-smoothstep(1.f,11.f,pane.edge);
    float remaining = max(f.barHits.x,max(f.barHits.y,f.barHits.z));
    float phase = f.playing>.5f ? .18f+.82f*smoothstep(0.f,.53f,1.f-remaining) : fract(.22f+f.time*.31f);
    if (f.playing>.5f && fract(f.beatCount*.5f)>.25f) phase=1.f-phase;
    float travel = f.railSelection.z<.86f ? f.railSelection.z/.86f : phase;
    if (f.railSelection.z<.86f && f.railSelection.x>f.railSelection.y) travel=1.f-travel;
    float width = min(f.paramSlots.w*(1.f+.53f*f.beat)*(1.f-.3f*f.railFold),span.x*.6f);
    float offset = local.x-.58f*(local.y-.5f*span.y);
    float beam = mix(-width-16.f,span.x+width+16.f,travel);
    // A held finger draws the beam to itself, and lets it go within a third of a second of the release.
    float follow = f.railPress.z>.5f ? 1.f : 1.f-smoothstep(0.f,.35f,f.railPress.w);
    float2 touch = f.railPress.xy-pane.span.xy;
    beam = mix(beam,touch.x-.58f*(touch.y-.5f*span.y),follow);
    float x = (offset-beam)/width;
    float glare = 1.f-smoothstep(0.f,1.f,abs(x));
    float glint = 1.f-smoothstep(0.f,.10f,abs(x+.3f));
    float second = 1.f-smoothstep(0.f,.065f,abs(x-.32f));
    float3 tint = mix(f.color0.rgb,f.color1.rgb,smoothstep(-.6f,.6f,x));
    float alpha;
    float3 ink;
    if (behind) {
        alpha = aura(pane,14.f)*(.07f+.5f*glare+.25f*pressSpot(pane.screen,f,34.f)+.2f*switchLevel(f));
        alpha = min(planeCap(pane,.55f),alpha);
        ink = mix(tint,f.paramSlots.rgb,.3f);
    } else if (pane.plane == 1) {
        ink = mix(mix(tint,f.paramSlots.rgb,.1f*bevel),float3(1.f),.68f*glint);
        alpha = rim*(.08f+.3f*f.beat+.35f*glare)+(.14f+.46f*bevel)*(glare+.6f*glint+.35f*second)+.18f*pressSpot(pane.screen,f,22.f);
        alpha = min(.95f,alpha)*pane.clip;
    } else {
        float top = smoothstep(.3f,1.f,pane.local.y/pane.size.y);
        float tap = pressRing(pane.screen,f,160.f,1.8f);
        alpha = rimLine(pane)*(.08f+(.6f*glare+.5f*glint)*(.45f+.55f*top))+.55f*tap*(.4f+.6f*bevel)+.12f*glint*bevel;
        ink = mix(mix(tint,f.paramSlots.rgb,.2f),float3(1.f),.7f);
        alpha = min(planeCap(pane,.8f),alpha)*pane.clip;
    }
    return float4(ink*alpha,alpha);
}
