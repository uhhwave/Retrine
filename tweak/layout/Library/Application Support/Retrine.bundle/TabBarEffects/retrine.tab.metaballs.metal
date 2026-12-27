fragment float4 cloverFragment(float4 pos [[position]], constant Frame &f [[buffer(0)]]) {
    Pane pane = paneAt(pos,f);
    bool behind = pane.plane == 0;
    if (behind ? pane.index == 2 : pane.clip <= 0.f) return float4(0.f);
    float2 span = pane.span.zw, local = pane.screen - pane.span.xy;
    float rim = 1.f-smoothstep(.8f,3.f,pane.edge);
    float bevel = 1.f-smoothstep(1.f,11.f,pane.edge);
    float t = f.time*.54f*f.paramSlots.y;
    float4 phase = float4(0,1.7f,3.2f,5.1f)+t*float4(1,-.8f,1.3f,-1.1f);
    float4 x = local.x-span.x*(.5f+.46f*cos(phase));
    bool paired = f.miniRect.z>0;
    float4 height = paired ? .5f+.46f*sin(1.6f*phase) : float4(1,0,1,0);
    float squash = (paired ? 1.25f : 3.15f)*(1.f+.6f*f.railFold);
    float4 y = (local.y-span.y*height)*squash+9.f*sin(1.6f*phase);
    float4 field = (1160.f+f.bass*620.f+f.beat*1740.f)/(x*x+y*y+340.f);
    float total = dot(field,float4(1.f));
    float blend = (field.z+field.w)/total;
    float wave = length(pane.screen-pane.center)-230.f*f.railSelection.z;
    total += (1.f-smoothstep(0.f,1.1f,f.railSelection.z))*1550.f/(wave*wave+360.f);
    float switching = switchLevel(f), held = pressHeld(f);
    float2 lens = (pane.screen-pane.lens)*float2(1.f,2.2f);
    total += switching*1250.f/(dot(lens,lens)+420.f);
    float2 touch = (pane.screen-f.railPress.xy)*float2(1.f,1.8f);
    total += held*1700.f/(dot(touch,touch)+300.f);
    float3 ink = mix(f.color0.rgb,f.color1.rgb,smoothstep(.24f,.76f,blend));
    float body = smoothstep(.42f,1.85f,total);
    float lip = 1.f-smoothstep(.02f,.22f,abs(total-1.15f));
    float alpha;
    if (behind) {
        float glow = aura(pane,14.f+6.f*f.beat)*(1.f-.35f*f.railFold);
        alpha = min(planeCap(pane,.6f),glow*(.1f+.34f*body+.3f*held+.22f*switching)*f.paramSlots.x);
    } else if (pane.plane == 1) {
        alpha = (body*(.11f+(.45f+.43f*f.beat)*bevel)+lip*(.08f+.42f*bevel)+rim*(.08f+.27f*body))*f.paramSlots.x;
        ink = mix(ink,float3(1.f),.28f*lip*bevel+.18f*rim);
        alpha = min(.9f,alpha)*pane.clip;
    } else {
        float top = smoothstep(.2f,.9f,pane.local.y/pane.size.y);
        float ring = pressRing(pane.screen,f,170.f,2.2f)*(.35f+.65f*bevel);
        alpha = (rimLine(pane)*(.1f+.55f*body)*(.5f+.5f*top)+.35f*lip*bevel+.05f*body*(.4f+.6f*top)+.7f*ring)*f.paramSlots.x;
        ink = mix(ink,float3(1.f),.55f);
        alpha = min(planeCap(pane,.75f),alpha)*pane.clip;
    }
    return float4(ink*alpha,alpha);
}
