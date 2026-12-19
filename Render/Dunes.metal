// Display P3 dune exposures. The sunlit face, the lee of the ridge and the
// upper atmosphere each have their own lighting response, all on a 90 s loop.
struct DesertLight {
    float3 zenith, horizon, cloud, shade, reflected, sand, crest;
    float nightMix;
};
static DesertLight exposure(uint s) {
    switch(s) {
    case 0: return {Color(57,53,135),Color(193,183,246),Color(214,195,255),
        Color(12,11,38),Color(51,41,109),Color(153,143,227),Color(244,234,255),.16f};
    case 1: return {Color(99,118,150),Color(202,211,229),Color(246,246,252),
        Color(15,21,35),Color(70,82,105),Color(166,179,205),Color(248,248,255),.48f};
    case 2: return {Color(57,105,176),Color(185,205,232),Color(245,246,253),
        Color(40,40,52),Color(121,97,83),Color(215,171,120),Color(254,226,182),.06f};
    case 3: return {Color(39,53,101),Color(248,164,119),Color(245,176,157),
        Color(17,19,43),Color(59,55,88),Color(175,117,114),Color(255,206,162),.03f};
    case 4: return {Color(6,9,41),Color(48,61,135),Color(94,92,166),
        Color(3,5,22),Color(19,24,71),Color(59,62,148),Color(163,171,239),.81f};
    default: return {Color(3,5,18),Color(53,64,111),Color(84,82,134),
        Color(3,5,15),Color(18,24,43),Color(68,81,111),Color(177,189,222),.95f};
    }
}
static float windHash(float2 p) {
    float3 h=fract(float3(p.xyx)*float3(.1031f,.1030f,.0973f));
    h+=dot(h,h.yzx+31.11f);
    return fract((h.x+h.y)*h.z);
}
static float driftNoise(float2 p) {
    float2 i=floor(p), u=fract(p);
    u=u*u*(3.f-2.f*u);
    return mix(mix(windHash(i),windHash(i+float2(1,0)),u.x),
               mix(windHash(i+float2(0,1)),windHash(i+float2(1,1)),u.x),u.y);
}
static float cirrus(float2 p) {
    float sum=0.f, scale=.54f;
    for(int i=0;i<5;++i){
        sum+=driftNoise(p)*scale;
        p=float2(1.87f*p.x-.78f*p.y,.78f*p.x+1.87f*p.y)+float2(3.9f,17.3f);
        scale*=.49f;
    }
    return sum;
}
static Color desertSky(float2 uv,float2 sourceUV,float t, uint s, DesertLight light,
                       texture2d<float,access::sample> day) {
    constexpr sampler smp(coord::normalized,address::mirrored_repeat,filter::linear);
    float x=uv.x,y=uv.y;
    float phase=t+float(s)*.91f;
    float k=wave(phase);
    float toward=s==3?1.f-x:x;
    float atm=saturate(y*1.99f+.09f-.14f*toward);
    Color c=mix(light.zenith,light.horizon,atm*(1.48f-.48f*atm));
    if(s==3) {
        float air=clamp((y+.02f)*2.35f,0.f,1.f);
        c=mix(light.zenith,Color(154,139,177),ramp(-.10f,.73f,air));
        c=mix(c,light.horizon,ramp(.41f,1.0f,air));
    }
    float2 flow=float2(.051f*sin(phase),.011f*cos(phase));
    float2 uvCloud=sourceUV+flow;
    float3 sample=day.sample(smp,uvCloud).rgb;
    float detail=(sample.r-sample.b)*1.65f;
    float cloudBase=smoothstep(.012f,.32f,detail)*(1.f-ramp(.186f,.272f,y));
    float2 v=(uv+float2(.085f*cos(phase),.022f*sin(phase)))*float2(4.7f,14.f);
    float mist=cirrus(v+float2(.06f*sin(phase*2),.06f*cos(phase)));
    float wisps=ramp(.25f,.79f,mist);
    float clouds=(cloudBase*(.64f+.32f*wisps)+.23f*wisps*wisps)*(1.f-ramp(.19f,.47f,y));
    c=mix(c,light.cloud,clouds*(s<4?.74f:.055f));
    float sunX=(s==3?.74f:.24f)+.07f*sin(phase);
    float2 source=float2(sunX,.344f+.041f*cos(phase));
    float glow=pool(uv,source,float2(.194f,.169f));
    if(s==0||s==3) {
        c=mix(c,light.crest,glow*(.53f+.16f*k));
        c+=Color(15,10,4)*pool(uv,source,float2(.074f,.083f));
    } else if(s<3) c+=Color(19,15,7)*glow;
    if(s>=4) {
        // The sky rotates a few degrees about the pole during a slow orbit.
        float angle=.031f*sin(phase);
        float2 p=(uv-float2(.63f,.49f))*float2(1.54f,1.f);
        float2 coord=float2(cos(angle)*p.x-sin(angle)*p.y,
                            sin(angle)*p.x+cos(angle)*p.y)/float2(1.54f,1.f)+float2(.63f,.49f);
        float2 lane=float2(coord.x+.36f*coord.y-.44f,coord.y);
        float cloud=cirrus(coord*float2(7.f,4.f)+float2(11,5));
        float dust=cirrus(coord*float2(28.f,17.f)+2.f);
        float band=bell((lane.x+.061f*(cloud-.5f))/.135f);
        float milky=band*max(0.f,cloud*.88f+dust*.65f-.41f);
        c+=Color(42,37,66)*milky*(s==6?.44f:.97f);
        float stars=starlight(coord,26.f,t)+.69f*starlight(coord+.24f,51.f,t)
                 +(.35f+.59f*band)*starlight(coord+.58f,96.f,t)
                 +.39f*starlight(coord+float2(.78f,.53f),67.f,t)
                 +.25f*starlight(coord+float2(.57f,.88f),119.f,t);
        stars*= (1.f-.70f*ramp(.21f,.495f,y))*(s==6?.93f:1.29f);
        c+=Color(187,202,250)*stars;
        c+=Color(7,8,16)*glow*(.58f+.42f*k);
    }
    return c*(.966f+.034f*k);
}
static Color desertGround(float2 uv,float t,uint s,DesertLight light,float3 a,float3 n) {
    float x=uv.x,y=uv.y;
    float phase=t+.91f*float(s);
    float day=dot(a,float3(.30f,.59f,.11f))*255.f;
    float moon=dot(n,float3(.30f,.59f,.11f))*255.f;
    float sunlit=saturate((day-19.f)/165.f);
    float moonlit=saturate((moon-15.f)/131.f);
    float direction=.29f+.34f*sin(phase+.45f);
    float travel=bell((x+.26f*y-.625f-.34f*sin(phase))/.30f);
    float val=mix(sunlit,moonlit,light.nightMix);
    float crest=saturate((a.r-a.b)*1.65f);
    float sweep=wave(5.6f*x-3.4f*y+phase);
    float penumbra=wave(10.4f*x+4.1f*y-2.f*phase);
    // Haze passes between the light and the surface. Gradual changes are most
    // visible on the sun-facing sand and affect the horizon at a different rate.
    float gain=.924f+.063f*sweep+.12f*travel+.039f*penumbra;
    val=clamp(val*gain,0.f,1.09f);
    Color base=mix(light.shade,light.reflected,min(val/.274f,1.f));
    base+= (light.sand-light.reflected)*saturate((val-.274f)/.422f);
    base+= (light.crest-light.sand)*saturate((val-.696f)/.32f);
    float diffuse=bell((x+.41f*y-.58f-direction)/.235f)*(.23f+.77f*crest);
    if(s==0) base+=Color(21,11,18)*diffuse;
    if(s==3) base+=Color(32,18,6)*diffuse;
    if(s==2) {
        // Preserve the grains and the natural hue of the sunlit exposure.
        Color sand=a*Color(258,269,281)+Color(15,12,9);
        float facing=ramp(.04f,.45f,sunlit);
        base=mix(base,sand*gain,.42f*facing);
        base+=Color(10,8,4)*diffuse;
    }
    if(s==4) base+=Color(17,8,29)*diffuse;
    if(s==6) base+=Color(12,14,37)*(.16f+val)*(.24f+.76f*wave(t+5.f*x));
    float glint=wave(8*x-12*y+2*phase)*smoothstep(.68f,.96f,val);
    base+=Color(12,13,13)*glint;
    float farHaze=bell((y-.465f)/.075f)*(1.f-ramp(.03f,.114f,min(x,1.f-x)));
    base=mix(base,light.horizon,.18f*farHaze);
    return base;
}
// Integrate the 6K photos over a pixel footprint. The luma-guided wider pass
// takes the grit off smooth slopes without smearing the narrow shadow line.
kernel void filterSand(texture2d<float,access::write> filtered [[texture(0)]],
                       texture2d<float,access::sample> day [[texture(1)]],
                       texture2d<float,access::sample> edge [[texture(2)]],
                       texture2d<float,access::sample> night [[texture(3)]],
                       uint2 pos [[thread_position_in_grid]]) {
    constexpr sampler smp(coord::normalized,address::clamp_to_edge,filter::linear);
    float2 size=float2(filtered.get_width(),filtered.get_height());
    float2 uv=(float2(pos)+.5f)/size;
    float2 q=(uv-.5f)*float2(size.x/size.y*(9.f/16.f),1.f)+.5f;
    float ridge=edge.sample(smp,float2(q.x,.5f)).r;
    if(q.y<ridge-.002f) {filtered.write(float4(0.f),pos); return;}
    float2 step=float2(1.f/6016.f,1.f/3384.f);
    q.y=max(q.y,ridge+4.5f*step.y);
    float3 lum=float3(.30f,.59f,.11f);
    float4 fine=0.f, coarse=0.f;
    float w0=0.f, w1=0.f;
    float3 guide=day.sample(smp,q).rgb;
    for(int j=-3;j<=3;++j)for(int i=-3;i<=3;++i) {
        float2 d=float2(i,j);
        float2 p=q+step*d;
        float3 a=day.sample(smp,p).rgb;
        float m=dot(night.sample(smp,p).rgb,lum);
        float4 pair=float4(a,m);
        float diff=dot(a-guide,lum);
        float r2=dot(d,d);
        float u=exp(-.82f*r2);
        float v=exp(-.17f*r2-365.f*diff*diff);
        fine+=u*pair;
        coarse+=v*pair;
        w0+=u;
        w1+=v;
    }
    fine/=w0;
    coarse/=w1;
    // Keep the day exposure's real ripple detail. The high-ISO night
    // exposure needs a gentler response, particularly in deep shadows.
    float4 value=mix(fine,coarse,float4(.29f,.29f,.29f,.72f));
    filtered.write(value,pos);
}

kernel void duneLandscape(texture2d<float,access::write> luma [[texture(0)]],
                     texture2d<float,access::write> chroma [[texture(1)]],
                     texture2d<float,access::sample> day [[texture(2)]],
                     texture2d<float,access::sample> edge [[texture(3)]],
                     texture2d<float,access::read> terrain [[texture(4)]],
#ifdef POLAR_SKY
                      texture2d<float> atlas [[texture(5)]],
                      texture2d<float> aurora [[texture(6)]],
#endif
                     constant float &phase [[buffer(0)]],
                     constant uint &variant [[buffer(1)]],
                     uint2 block [[thread_position_in_grid]]) {
    if(block.x>=chroma.get_width()||block.y>=chroma.get_height()) return;
    constexpr sampler smp(coord::normalized,address::clamp_to_edge,filter::linear);
    float2 size=float2(luma.get_width(),luma.get_height());
    float2 aperture=float2((size.x/size.y)/(16.f/9.f),1.f);
    float px=1.24f/size.y;
    const float scale=65535.f/64.f;
    float2 cbcr=0.f;
    float t=tau*phase;
    DesertLight light=exposure(variant);
    for(uint j=0;j<2;j++) for(uint k=0;k<2;k++){
        uint2 dst=block*2+uint2(k,j);
        float2 uv=(float2(dst)+.5f)/size;
        float2 q=(uv-.5f)*aperture+.5f;
        float h=edge.sample(smp,float2(q.x,.5f)).r;
        float weight=ramp(-px,px,uv.y-h);
        Color c=0.f;
        if(weight<1.f) {
#ifdef POLAR_SKY
            c=polarSky(uv,t,true,atlas,aurora);
#else
            c=desertSky(uv,q,t,variant,light,day);
#endif
        }
        if(weight>0.f) {
            float4 sand=terrain.read(dst);
            Color land=desertGround(uv,t,variant,light,sand.rgb,float3(sand.a));
            c=mix(c,land,weight);
        }
        c=clamp(c,0.f,255.f);
        if(variant!=2 && variant!=3) {
            c.r=min(c.r,mix(c.g,c.b,.64f));
            c.g=min(c.g,mix(c.r,c.b,.445f));
        }
        c/=255.f;
        // Fixed sub-code dither keeps dawn and night gradients continuous.
        float v=dot(c,float3(.2126f,.7152f,.0722f));
        float dither=windHash(float2(dst)+.71f)-.5f;
        luma.write(float4(round(64.f+876.f*v+dither)/scale),dst);
        cbcr+=(c.br-v)/float2(1.8556f,1.5748f);
    }
    chroma.write(float4(round(512.f+224.f*cbcr)/scale,0.f,1.f),block);
}
