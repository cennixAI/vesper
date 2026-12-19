// Draw the auroral oval separately from the stars. The interstellar dust
// and point sources move together behind the much nearer curtains.
static float pn(float2 p) {
    float2 cell=floor(p),f=fract(p);
    f=f*f*f*(f*(6.f*f-15.f)+10.f);
    return mix(mix(starRandom(cell).x,starRandom(cell+float2(1,0)).x,f.x),
               mix(starRandom(cell+float2(0,1)).x,starRandom(cell+1.f).x,f.x),f.y);
}
static float pf(float2 p) {
    float a=.49f,v=0.f;
    for(int k=0;k<7;k++){
        v+=a*pn(p);
        p=float2(1.721f*p.x-1.14f*p.y,1.14f*p.x+1.721f*p.y)+24.6f;
        a*=.528f;
    }
    return v;
}
static float pinStar(float2 p,float spacing,float chance,float sigma,float seed) {
    float2 cell=p/spacing+seed;
    float3 rnd=starRandom(floor(cell)+float2(seed,7.5f*seed));
    if(rnd.z>chance) return 0.f;
    float intensity=rnd.z/chance;
    float2 r=(fract(cell)-.5f-.76f*(rnd.xy-.5f))*spacing;
    float width=sigma*(.65f+.45f*intensity*intensity);
    float d=dot(r,r)/(width*width);
    float light=exp(-d)+.135f*exp(-.123f*d)+.019f*exp(-.0125f*d);
    return light*(.105f+1.1f*intensity*intensity*intensity);
}
kernel void polarAtlas(texture2d<float,access::write> field [[texture(0)]],
                       constant float &desert [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
    float2 pix=float2(gid)+.5f;
    float2 p=pix/float2(field.get_width(),field.get_height());
    float2 q=p*float2(2.f,1.f)+desert*7.33f;
    float2 warp=float2(pf(4.72f*q+27.f),pf(3.55f*q+5.8f))-.5f;
    float2 st=q+.142f*warp;
    float x=mix(1.f-p.x,p.x,desert);
    float lane=x-.28f-.235f*p.y+.092f*warp.y;
    float wide=bell(lane/.168f);
    float dust=pf(9.f*st+13.f);
    float strands=pf(39.f*st+8.4f);
    float mottled=saturate(1.6f*dust+.84f*strands- .52f);
    float clouds=wide*(.24f+.63f*mottled+.2f*strands)*(.43f+.57f*pf(3.f*q));
    clouds*=1.f-.85f*bell((lane+.033f*strands)/.021f);
    float stars=.50f*pinStar(pix,12.f,.19f+.32f*clouds,.72f,6.3f)
               +.69f*pinStar(pix,33.f,.44f,1.11f,4.1f)
               +1.05f*pinStar(pix,71.f,.38f,1.58f,8.2f)
               +1.62f*pinStar(pix,218.f,.43f,2.15f,17.8f)
               +.46f*pinStar(pix,5.f,.33f*clouds,.76f,19.f);
    float3 galactic=mix(float3(.053f,.085f,.22f),float3(.185f,.126f,.29f),dust)*clouds;
    galactic+=float3(.018f,.017f,.042f)*pf(5.f*st+38.14f);
    field.write(float4(galactic,stars),gid);
}

struct PolarPoint {
    float4 position [[position]];
    float altitude [[sample_perspective]];
    float luminance [[sample_perspective]];
    float hue [[sample_perspective]];
    float amplitude [[sample_perspective]];
    float length [[sample_perspective]];
};
static float2 orbitPath(float a) { return float2(cos(a),sin(a)); }
// Project vertical columns along a band folded in depth. As the projected
// tangent turns back on itself, several sheets can cover the same pixel.
vertex PolarPoint polarVertex(uint index [[vertex_id]],uint layer [[instance_id]],
                               constant float2 &params [[buffer(0)]]) {
    float desert=params.y;
    float t=params.x*tau+desert*1.57f;
    float u=float(index>>1u)/8192.f*1.70f-.35f;
    float j=float(layer);
    float phi=j*2.07f+t;
    float slide=.055f*sin(phi)+.023f*cos(2.f*t-j);
    float x=u+slide;
    float h=sin(5.72f*u+.46f*cos(phi)+1.6f*j+desert*1.17f);
    float arc=.285f+.125f*h+.034f*cos(12.6f*u+t+2.4f*j)+.022f*sin(phi);
    if(layer==1) arc=.366f-.077f*h+.058f*sin(8.4f*u-t+1.17f);
    if(layer==2) arc=.167f+.123f*sin(6.9f*u+.9f*sin(t)-.86f)-.024f*sin(2.f*t+u*17.f);
    float coil=bell((u-.29f-.104f*cos(phi))/.17f)+.71f*bell((u-.814f+.062f*sin(phi))/.143f);
    float a=17.f*u+1.1f*sin(8.f*u+phi)+.59f*cos(t*2.f+j)+2.21f*j;
    float b=49.8f*u+.75f*sin(a+.2f*tau)+2.f*t-j;
    float c=115.f*u+.93f*cos(b+phi)+3.f*t;
    float fold=.26f+.85f*coil;
    x+=fold*(.060f*sin(a)+.008f*sin(b)+.0018f*cos(c));
    arc+=fold*(.061f*cos(a)+.017f*cos(b)+.0047f*sin(c));
    float seed=u+.014f*sin(14.f*u+t)+.0044f*cos(43.f*u-2.f*t);
    float2 p=float2(seed*8.f,13.3f*j)+orbitPath(phi)*.65f;
    float cloud=pf(p+float2(17.f,31.f));
    float w=pn(4.17f*p+orbitPath(t)*.77f);
    float flare=pn(float2(13.1f*p.x,11.3f*j)+orbitPath(2*t)*1.84f);
    float fine=pn(float2(seed*438.f,15.11f*j)+orbitPath(3*t+.33f)*3.1f);
    float threads=pn(float2(seed*1142.f,10.9f*j)+orbitPath(4*t)*2.63f);
    float rays=.085f+.145f*w+.38f*flare+.74f*fine*fine+.34f*threads*threads;
    float patch=pn(float2(22.5f*u+17.f*j,11.f)+orbitPath(phi)*.83f);
    float pulse=(.34f+.66f*wave(10.31f*u-2*t+j))*(.58f+.68f*patch);
    float lum=(.17f+1.27f*ramp(.27f,.68f,cloud))*pulse;
    float strength=layer==0?1.13f:layer==1?.57f:.39f;
    float height=.072f+.225f*cloud+.122f*w+.082f*flare;
    float depth=mix(.934f,.615f,desert);
    float foot=arc*depth+.021f;
    float alt=mix(-.088f,.65f,float(index&1u));
    float dy=alt*depth;
    float vanishing=mix(.39f,.66f,desert)+.10f*cos(t);
    float coordX=x+dy*((vanishing-x)*.43f+.019f*sin(13.f*u+phi));
    PolarPoint out;
    out.position=float4(2.f*coordX-1.f,1.f-2.f*(foot-dy)/.75f,0.f,1.f);
    out.altitude=alt;
    out.luminance=lum*strength;
    out.hue=.5f+.5f*cos(6.82f*u+t+1.1f*j+1.21f*desert);
    out.amplitude=rays;
    out.length=height;
    return out;
}
fragment half4 polarFragment(PolarPoint in [[stage_in]]) {
    // Evaluate each covered MSAA sample inside its own facet. Interpolating
    // at the pixel center extrapolates outside near-tangent subpixel folds.
    float y=clamp(in.altitude,-.088f,.65f);
    float v=max(y,0.f)/clamp(in.length,.07f,.54f);
    float edge=smoothstep(-.018f,.019f,y);
    float core=bell((y-.014f)/.023f);
    float low=bell((y-.026f)/.063f);
    float plume=exp(-v*3.45f)*edge*(1.f-smoothstep(.79f,1.44f,v));
    float rays=clamp(in.amplitude,0.f,1.72f);
    float3 blue=mix(float3(.072f,.24f,1.02f),float3(.28f,.113f,1.f),saturate(in.hue));
    float3 tint=mix(blue,float3(.72f,.123f,1.05f),smoothstep(.05f,.75f,v));
    float3 foot=mix(float3(.32f,.83f,1.3f),float3(.45f,.30f,1.14f),saturate(in.hue));
    float3 c=foot*core*(.25f+.35f*rays)*smoothstep(-.031f,.01f,y);
    c+=tint*(.073f*low*smoothstep(-.072f,.014f,y)+1.45f*plume*rays);
    return half4(half3(clamp(in.luminance*c,0.f,2.1f)),1.h);
}

static Color polarSky(float2 uv,float t,bool dune,texture2d<float> sky,texture2d<float> sheets) {
    constexpr sampler lens(coord::normalized,address::clamp_to_edge,filter::linear,mip_filter::linear);
    float phase=t+(dune?1.5f:0.f);
    float2 q=uv*float2(.86f,.9675f)+float2(.07f,.087f);
    float2 pos=(q-float2(.45f,.54f))*float2(2.f,1.f);
    float a=.019f*sin(phase);
    pos=float2(pos.x*cos(a)-pos.y*sin(a),pos.x*sin(a)+pos.y*cos(a));
    float4 atlas=sky.sample(lens,pos*float2(.5f,1.f)+float2(.45f,.54f),level(.15f));
    // Continuous shear at different altitudes softens the edges where
    // a narrow sheet becomes tangent to the camera.
    float2 v=uv*float2(7.9f,3.1f);
    float2 r=orbitPath(t);
    float2 d=float2(pn(v+.32f*r+3.f),pn(v+19.f-.42f*r))-.5f;
    float2 flow=v+1.24f*d;
    float2 d1=float2(pn(flow*2.11f+.4f*r+5.f),pn(flow*2.23f-.59f*r))-.5f;
    float f=pn((flow+.57f*d1)*4.17f+orbitPath(2.f*t)*.5f);
    float mist=pn(flow*float2(13.4f,9.7f)+1.7f*d1-.6f*r)-.5f;
    float2 distortion=d*float2(.061f,.131f)+d1*float2(.018f,.036f)
                     +float2(.009f,.014f)*(f-.5f)+float2(.003f,.0042f)*mist;
    float2 warped=uv+distortion*float2(1.f,dune?.70f:1.f);
    // Avoid pinning the border pixels of the curtain to the sky.
    float2 p=mix(uv,warped,smoothstep(0.f,.053f,min(uv.x,1.f-uv.x))*
                    smoothstep(0.f,.084f,uv.y))/float2(1.f,.75f);
    float3 aur=.19f*sheets.sample(lens,p,level(.63f)).xyz
              +.36f*sheets.sample(lens,p,level(1.61f)).xyz
              +.27f*sheets.sample(lens,p,level(2.76f)).xyz
              +.21f*sheets.sample(lens,p,level(4.3f)).xyz
              +.20f*sheets.sample(lens,p,level(6.2f)).xyz;
    float air=ramp(-.07f,dune?.52f:.64f,uv.y);
    float3 base=mix(float3(.006f,.011f,.045f),dune?float3(.115f,.152f,.34f):float3(.103f,.064f,.34f),air);
    float stars=atlas.w*1.42f*(.90f+.10f*cos(3.f*t+330.f*uv.x+212.f*uv.y))*(1.f-.67f*air);
    float3 linear=base+atlas.xyz*1.65f*(1.f-.73f*air)+float3(.86f,.91f,1.06f)*stars;
    linear+=aur*1.33f*(.92f+.23f*f+.15f*mist);
    float3 out=1.f-exp(-linear);
    out.g=min(out.g,mix(out.r,out.b,.42f));
    out.r=min(out.r,mix(out.g,out.b,.60f));
    return out*255.f;
}
