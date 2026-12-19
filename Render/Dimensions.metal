#include <metal_stdlib>
using namespace metal;

constant float tau = 6.283185307179586f;
static float sq(float x) { return x*x; }
static float bell(float x) { return exp(-x*x); }
static float random01(float2 p) {
    float3 h=fract(p.xyx*float3(.1031f,.1030f,.0973f));
    h+=dot(h,h.yzx+33.33f);
    return fract((h.x+h.y)*h.z);
}
static float noise(float2 p) {
    float2 i=floor(p), d=fract(p);
    d=d*d*(3.f-2.f*d);
    return mix(mix(random01(i),random01(i+float2(1,0)),d.x),
               mix(random01(i+float2(0,1)),random01(i+1.f),d.x),d.y);
}

#ifdef TESSERACT
static float starDust(float2 p,float t) {
    float2 cell=floor(p), f=fract(p)-.5f;
    float h=random01(cell);
    float2 offset=float2(random01(cell+13.5f),random01(cell-7.2f))-.5f;
    float2 d=f-.78f*offset;
    return pow(h,6.f)*(.74f+.26f*cos(h*901.f+t*3.f))*exp(-dot(d,d)*870.f);
}

static float side(float2 p,float2 a,float2 b) {
    float2 v=b-a;
    return dot(p-a,float2(-v.y,v.x))*rsqrt(dot(v,v)+1e-10f);
}
// Each square stays convex after the two perspective projections. Use its
// four signed half-spaces for the glass, without a diagonal through the pane.
static float glass(float2 p,float2 a,float2 b,float2 c,float2 d,float px) {
    float4 e=float4(side(p,a,b),side(p,b,c),side(p,c,d),side(p,d,a));
    float span=max(min(min(e.x,e.y),min(e.z,e.w)), -max(max(e.x,e.y),max(e.z,e.w)));
    return smoothstep(-px,px,span)*(.45f+.55f*exp(-max(span,0.f)*65.f));
}
static float3 frost(float hue) {
    return mix(float3(.115f,.475f,1.f),float3(.615f,.195f,1.f),smoothstep(.03f,.96f,hue));
}
static float3 crystal(float2 p, float t,float px,constant float4 *v) {
    float2 q=p+float2(.045f*sin(t),.04f*cos(t));
    float rr=dot(p,p);
    float mist=.74f+.26f*noise(p*5.f+float2(cos(t),sin(t)));
    float3 color=float3(.010f,.012f,.037f)
             +float3(.012f,.045f,.163f)*exp(-dot(q+float2(.155f,.045f),q+float2(.155f,.045f))*7.6f)*mist
             +float3(.116f,.020f,.198f)*exp(-dot(q-float2(.19f,.12f),q-float2(.19f,.12f))*9.f)*mist;
    color+=float3(.54f,.64f,1.f)*(.32f*starDust(p*32.f,t)+.11f*starDust(p*60.f,-t));
    if (rr>.315f) return color;
    float3 haze=0.f, edge=0.f, spark=0.f, panes=0.f;
    // Every bit pair specifies a plane. Four translations per plane make
    // 24 glass squares. The 32 undirected edges are each visited once.
    for (uint i=0;i<16;i++) {
        float4 a=v[i];
        float2 x=p-a.xy;
        float r=dot(x,x);
        float3 tint=frost(a.w);
        float shimmer=.74f+.26f*sin(4.f*t+float(i)*5.8f);
        spark+=shimmer*(.35f+a.z)*((.45f*tint+.7f)*exp(-r*169000.f)
                +tint*(.27f*exp(-r*7000.f)+.095f*exp(-r*750.f))
                +(.6f*tint+.4f)*.29f*exp(-sq(x.x*41.f)-sq(x.y*1460.f)));
        for (uint j=1;j<16;j*=2) {
            if (i&j) continue;
            float4 b=v[i|j];
            float2 ab=b.xy-a.xy;
            float along=saturate(dot(x,ab)/(dot(ab,ab)+1e-10f));
            float2 delta=x-along*ab;
            float d2=dot(delta,delta);
            float4 m=mix(a,b,along);
            float bright=saturate(.13f+.92f*m.z);
            float3 ice=frost(m.w);
            float width=.00046f+bright*.00055f;
            float detail=exp(-d2/(sq(width)+.32f*sq(px)));
            float val=.53f+.59f*bright;
            float reflection=.20f+.80f*pow(.5f+.5f*cos(8.f*along+4.f*t+float(7*i+3*j)),6.f);
            float3 core=mix(ice,float3(.94f,.958f,1.f),.35f+.48f*reflection);
            // Two fainter spectral reflections on the bevel, colored by depth.
            float across=dot(delta,float2(-ab.y,ab.x))*rsqrt(dot(ab,ab)+1e-10f);
            float bevel=(.38f+.62f*reflection)*val*exp(-sq((abs(across)-.0023f)/.00074f));
            float3 glint=frost(m.w+.34f*sign(across))*bevel;
            edge=max(edge, core*val*detail+glint*.52f*smoothstep(.002f,.04f,min(along,1.f-along)));
            haze+=val*ice*(.32f*exp(-d2*134000.f)+.11f*exp(-d2*8300.f)+.045f*exp(-d2*550.f));
            if(j<8) {
                for (uint k=2*j;k<8;k*=2) {
                    if (i&k) continue;
                    float4 c=v[i|j|k],d=v[i|k];
                    float4 center=(a+b+c+d)*.25f;
                    float band=bell((p.x+.54f*p.y-center.x-.54f*center.y+.17f*sin(2.f*t+center.z*9.f)) * 11.f);
                    float alpha=glass(p,a.xy,b.xy,c.xy,d.xy,px)*(.042f+.12f*band+.070f*center.z);
                    panes+=frost(center.w)*alpha;
                }
            } else {
                for(uint k=1;k<8;k*=2) {
                    if(i&k) continue;
                    panes+=ice*.017f*glass(p,a.xy,b.xy,v[i|k|j].xy,v[i|k].xy,px);
                }
            }
        }
    }
    float3 lit=panes+haze+spark;
    color+=(1.f-color)*(1.f-exp(-lit));
    color+=edge*(1.f-color*.58f);
    // Keep the spectral edges blue/violet even near clipped highlights.
    color=saturate(color);
    color.g=min(color.g,mix(color.r,color.b,.43f));
    color.r=min(color.r,mix(color.g,color.b,.68f));
    return color;
}
#else
// Coordinates in the reference artwork. Ray/plane intersection for an
// orthographic view of an inclined disk, with a separate jet along its pole.
constant float2 lineOfNodes=float2(.9151163f,-.4031904f);
constant float2 pole=float2(.4031904f,.9151163f);
constant float2 origin=float2(1532.f,1132.f);
constant float inclinationCos=.201f;
constant float2 refSize=float2(2880.f,1620.f);
constexpr sampler linearClamp(coord::normalized, address::clamp_to_edge, filter::linear);

static float3 artwork(texture2d<float> src, float2 at) {
    return src.sample(linearClamp,at/refSize,level(0)).rgb;
}
static float2 unit(float angle) { return float2(cos(angle),sin(angle)); }
static float2 projectDisk(float r,float a) {
    return origin+r*(lineOfNodes*cos(a)+pole*(inclinationCos*sin(a)));
}
// Transport the emission along an orbit in two overlapping intervals.
// Crossfade at zero weight before an interval resets. This leaves the
// reference's broad illumination in place and avoids a seam at 2π.
static float3 advect(texture2d<float> src,float r,float a,float span,float age) {
    float f=fract(age);
    float3 c=artwork(src,projectDisk(r,a-span*(f-.5f)));
    return c*sq(sin(M_PI_F*f));
}
// Periodic cylindrical turbulence. Sampling in Cartesian coordinates around
// the circle avoids a polar texture seam. Differential flow between annuli
// uses integer windings so the gas comes home on frame 2700.
static float plasma(float r,float a,float rate,float time) {
    float b=a-time*rate+.0043f*r;
    float2 w=unit(b);
    float clouds=noise(float2(2.7f*w.x+.005f*r,3.4f*w.y+.012f*r));
    float eddy=noise(float2(5.8f*w.y-.012f*r,4.7f*w.x+.029f*r)+clouds);
    float density=clouds*.55f+eddy*.45f;
    float2 strands=unit(b+.006f*r+.34f*eddy);
    float z=r+10.f*density+4.3f*strands.y;
    float n=noise(float2(strands.x*7.f+.025f*r,z*.084f+strands.y*3.f));
    float fine=noise(float2(w.y*9.f-.016f*r,z*.19f+strands.x*4.f));
    return (density-.5f)*1.4f+(n-.5f)*.46f+(fine-.5f)*.23f;
}

// Color the base emission in deep indigo, electric purple, lilac and white.
// The colder side of a moving strand scatters more blue into the shadows.
static float3 spectrum(float l, float cool) {
    l=saturate(l);
    float3 shades=float3(.004f,.003f,.014f)
        +float3(.18f,.060f,.41f)*l
        +mix(float3(.29f,.063f,.402f),float3(.082f,.158f,.44f),cool)*smoothstep(.055f,.61f,l)
        +mix(float3(.233f,.242f,.154f),float3(.387f,.225f,.127f),cool)*smoothstep(.33f,.83f,l);
    return mix(shades,float3(1.f,.973f,1.f),smoothstep(.60f,1.05f,l));
}
// A hot region with a curved, trailing wake in the plane of the disk. Its
// velocity changes with orbital radius. A cosine window crosses ±π smoothly.
static float wake(float radius,float theta,float center,float width,float head,float extent,float flow) {
    float a=theta-head;
    float z=(radius-center)/width + .64f*sin(a)+flow*.55f;
    float window=exp((cos(a)-1.f)*extent);
    float streak=bell(z*2.4f)*.52f+bell(z*6.f-1.6f)*.32f+bell(z*.69f)*.45f;
    return window*(streak*(.82f+.42f*flow)+.17f*bell(z*.38f));
}
// Small bright knots traveling at the head of selected filaments.
// Evaluate projected positions so that they stay round at the near edge.
static float glint(float2 pos,float orbit,float head,float size) {
    float2 d=(pos-projectDisk(orbit,head))/size;
    float r2=dot(d,d);
    return exp(-r2)*.73f+exp(-r2*.034f)*.25f+exp(-r2*.0029f)*.10f;
}
static float3 accretion(float2 pixel,float t,texture2d<float> ref) {
    float2 delta=pixel-origin;
    float u=dot(delta,lineOfNodes), h=dot(delta,pole);
    float y=h/inclinationCos, r=length(float2(u,y));
    float theta=atan2(y,u);
    float3 base=artwork(ref,pixel);
    float dist=length(delta);
    float upper=smoothstep(-9.f,11.f,18.f-h);
    float body=(1.f-smoothstep(108.f,114.f,dist))*upper;
    float jetSpace=bell((u-20.f)/218.f)*smoothstep(133.f,280.f,-h);
    float disk=(1.f-body)*smoothstep(99.f,210.f,r)*(1.f-smoothstep(1590.f,3210.f,r))*(1.f-jetSpace);
    float3 tex=base;
    float flow=0.f,stream=0.f, glow=0.f, sparks=0.f, lane=0.f;
    if (disk>.0001f) {
        float age=t*(19.f/tau);
        float speed=1.12f*pow(430.f/max(285.f,r),1.26f);
        float3 drift=advect(ref,r,theta,speed,age)+advect(ref,r,theta,speed,age+.5f);
        // Keep the foreground rim, the shadow and the jet in their own layers.
        float surface=smoothstep(536.f,780.f,r)*(1.f-smoothstep(1110.f,1340.f,abs(u)))*
                      (1.f-smoothstep(394.f,478.f,h))*(1.f-jetSpace)*
                      (1.f-bell(u/432.f)*smoothstep(90.f,210.f,-h));
        tex=mix(base,drift,surface*disk*.90f);

        // 7.5, 11.25, 18, 30 and 45 seconds per revolution, blended
        // across annuli so the inner disk visibly overtakes the outside.
        float inner=plasma(r,theta,12.f,t);
        float middle=plasma(r,theta,8.f,t);
        float outer=plasma(r,theta,5.f,t);
        float far=plasma(r,theta,3.f,t);
        float fringe=plasma(r,theta,2.f,t);
        flow=mix(mix(inner,middle,smoothstep(172.f,426.f,r)),outer,smoothstep(442.f,769.f,r));
        flow=mix(flow,mix(far,fringe,smoothstep(1310.f,2120.f,r)),smoothstep(780.f,1290.f,r));
        float spiral=theta+.0032f*r+.36f*flow;
        lane=cos(spiral*2.f-9.f*t+.75f*sin(4.f*theta-8.f*t+.0047f*r));
        float braid=pow(.5f+.5f*cos(r*.16f+spiral*3.f-18.f*t),4.f);
        stream=.091f*(braid-.3f)*bell((r-440.f)/650.f)+.044f*lane;
        // Cross the camera-facing half at different times. The far side
        // passes behind the black center and into the blue backlight.
        float a=11.f*t+2.27f, b=7.f*t+.67f, c=5.f*t-2.44f;
        float d=4.f*t+.33f, e=3.f*t+2.91f, f=2.f*t-1.32f;
        glow=.76f*wake(r,theta,253.f,61.f,a,8.f,flow)
            +.67f*wake(r,theta,462.f,86.f,b,6.f,flow)
            +.69f*wake(r,theta,689.f,108.f,c,7.f,flow)
            +.59f*wake(r,theta,904.f,134.f,d,5.f,flow)
            +.54f*wake(r,theta,1190.f,167.f,e,5.f,flow)
            +.38f*wake(r,theta,1580.f,177.f,f,8.f,flow);
        sparks=glint(pixel,253.f,a+.15f,2.7f)+glint(pixel,462.f,b+.18f,3.f)
             +glint(pixel,689.f,c+.12f,3.1f)+glint(pixel,904.f,d+.1f,2.6f)
             +glint(pixel,1190.f,e+.17f,2.5f)+glint(pixel,1580.f,f+.13f,2.1f);
    }
    float l=dot(tex,float3(.45f,.40f,.15f));
    float gas=disk*smoothstep(.012f,.29f,l);
    float signal=(.39f*flow+stream+.24f*glow)*gas;
    float brightness=l+signal*(1.f-.55f*l);
    float cool=saturate(.30f+.25f*lane+.42f*flow+.25f*sin(3.f*theta+.0042f*r-10.f*t));
    float3 col=spectrum(brightness,cool);
    // Keep the cobalt jet and blue-white stars distinct from the disk.
    float sky=smoothstep(-.105f,.14f,base.b-base.r);
    float3 nebula=float3(.46f,.55f,1.f)*(.19f*base.r+.41f*base.g+.78f*base.b);
    float3 stellar=mix(float3(.32f,.17f,.74f),float3(.85f,.89f,1.f),smoothstep(.12f,.78f,l))*l;
    float galaxy=(1.f-smoothstep(820.f,1080.f,pixel.x))*(1.f-smoothstep(266.f,523.f,pixel.y));
    col=mix(col,nebula,sky*(1.f-disk));
    col=mix(col,stellar,galaxy*.60f);
    col+=gas*(float3(.69f,.53f,.98f)*glow*.38f+float3(.85f,.83f,.99f)*sparks)*(1.f-col);
    float ring=bell((r-185.f-3.8f*sin(3.f*theta-18.f*t))/9.f);
    col+=float3(.58f,.41f,1.f)*ring*disk*(.42f+.32f*cos(2.f*theta-21.f*t));

    // Thin, glancing rim with a rotating highlight and a dark interior.
    float arc=smoothstep(3.f,46.f,-h);
    float rim=dist-110.2f;
    float glimmer=.71f+.29f*cos(atan2(h,u)*2.f-14.f*t);
    col+=arc*glimmer*(float3(.84f,.73f,1.f)*(.82f*bell(rim/2.15f)+.29f*bell(rim/7.f))+
                    float3(.12f,.071f,.28f)*bell((rim-3.f)/19.f));
    col=mix(col,float3(.002f,.001f,.007f),body*(1.f-smoothstep(90.f,109.f,dist))*.90f);

    // Project the moving helical jet onto the fixed view. A pulse travels
    // along it while thinner strands wind around the line of sight.
    float along=-h-184.f;
    if (along>-140.f && abs(u)<442.f) {
        float f=max(0.f,along);
        float radius=39.f+5.7f*sqrt(f);
        float center=8.f+.032f*f+19.f*sin(.009f*f-7.f*t)+9.f*cos(.012f*f-4.f*t);
        float x=(u-center)/radius;
        float visible=smoothstep(-18.f,103.f,along);
        float plume=bell(x*.94f)*visible;
        float pulse=.5f+.5f*cos(.018f*f-17.f*t+.6f*sin(.01f*f-6.f*t));
        float3 wisps=0.f;
        for (int i=0;i<7;i++) {
            float seed=float(i);
            float a=.009f*f-8.f*t+seed*2.4f+.38f*sin(.013f*f-11.f*t+seed);
            float2 helix=unit(a);
            float radiusFactor=.29f+.104f*seed;
            float d=x-helix.x*radiusFactor;
            float bright=.68f+.31f*helix.y;
            float yarn=.46f*bell(d*41.f)+.42f*bell(d*13.f)+.21f*bell(d*4.f);
            float knots=.54f+.46f*cos(.021f*f-17.f*t+seed*5.f);
            wisps+=mix(float3(.35f,.11f,.82f),float3(.33f,.61f,1.f),knots)*bright*yarn;
        }
        float flare=bell((along-57.f)/118.f)*bell(u/104.f);
        col+=((.27f+.51f*pulse)*wisps*visible+float3(.35f,.24f,.89f)*plume*(.038f+.125f*pulse)
            +flare*float3(.62f,.71f,.99f)*(.16f+.10f*cos(11.f*t)))*(1.f-col);
        col*=1.f+.18f*plume*(pulse-.5f);
    }
    if (pixel.y<520.f && pixel.x<1040.f) {
        float stars=smoothstep(.24f,.87f,base.b)*(1.f-smoothstep(810.f,1040.f,pixel.x));
        float phase=random01(floor(pixel/6.f))*tau;
        col+=stars*(1.f-col)*(.28f+.47f*sq(sin(t*4.f+phase)));
    }
    // Protect violet highlights from clipping into magenta as wakes overlap.
    col=saturate(col);
    float violet=mix(.73f,.38f,smoothstep(.79f,.98f,col.r));
    col.r=min(col.r,mix(col.g,col.b,violet));
    col.g=min(col.g,mix(col.r,col.b,.41f));
    return col;
}

#endif

kernel void renderDimension(texture2d<float,access::write> luma [[texture(0)]],
                            texture2d<float,access::write> chroma [[texture(1)]],
#ifdef TESSERACT
                            constant float4 *vertices [[buffer(2)]],
#else
                            texture2d<float> reference [[texture(2)]],
#endif
                            constant float &phase [[buffer(0)]],
                            uint2 block [[thread_position_in_grid]]) {
    float2 size=float2(luma.get_width(),luma.get_height());
    const float scale=65535.f/64.f;
    float2 cbcr=0.f;
    for(uint j=0;j<2;j++) for(uint k=0;k<2;k++) {
        uint2 dst=block*2+uint2(k,j);
        float2 p=(float2(dst)+.5f-.5f*size)/size.y;
#ifdef TESSERACT
        float3 c=crystal(p,phase*tau,1.f/size.y,vertices);
#else
        float3 c=accretion(p*1620.f+float2(1440,810),phase*tau,reference);
#endif
        float l=dot(c,float3(.2126f,.7152f,.0722f));
        luma.write(float4(round(64.f+876.f*l)/scale),dst);
        cbcr+=(c.br-l)/float2(1.8556f,1.5748f);
    }
    chroma.write(float4(round(512.f+224.f*cbcr)/scale,0.f,1.f),block);
}
