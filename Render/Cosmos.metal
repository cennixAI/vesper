#include <metal_stdlib>
using namespace metal;
constant float tau = 6.28318530718f;
constant float3 ice = float3(.74f,.84f,1.f);
constant float3 violet = float3(.51f,.15f,1.f);
constant float3 blue = float3(.105f,.32f,1.f);
static float sq(float x){return x*x;}
static float bell(float x){return exp(-x*x);}
static float2 turn(float angle){return float2(cos(angle),sin(angle));}
static float2 perp(float2 v){return float2(-v.y,v.x);}
static float2 rotate(float2 p, float a){float2 d=turn(a);return p.x*d+p.y*perp(d);}
static float hash(float2 p){
    float3 v=fract(p.xyx*float3(.1031f,.1030f,.0973f));
    v+=dot(v,v.yzx+33.33f);
    return fract((v.x+v.y)*v.z);
}
static float n2(float2 p){
    float2 i=floor(p), f=fract(p);
    f=f*f*(3.f-2.f*f);
    return mix(mix(hash(i),hash(i+float2(1,0)),f.x),mix(hash(i+float2(0,1)),hash(i+1.f),f.x),f.y);
}
static float n3(float3 p){
    float z=fract(p.z);
    float2 off=float2(37.f,157.f);
    float2 uv=p.xy+off*floor(p.z);
    return mix(n2(uv),n2(uv+off),z*z*(3.f-2.f*z));
}
static float cloud(float2 p){
    float sum=0.f,amp=.53f;
    for(int i=0;i<5;i++){
        sum+=amp*n2(p);
        p=float2(1.64f*p.x-1.22f*p.y,1.22f*p.x+1.64f*p.y)+13.41f;
        amp*=.50f;
    }
    return sum;
}
// A jittered lens point spread function with a soft core, light bloom and
// star-specific scintillation. The sky position is stable across frames.
static float star(float2 p,float t,float sigma,float odds){
    float2 cell=floor(p);
    float h=hash(cell);
    if(h<odds) return 0.f;
    float2 d=fract(p)-.5f-.76f*(float2(hash(cell+9.15f),hash(cell+75.42f))-.5f);
    float lum=(h-odds)/(1.f-odds);
    float r2=dot(d,d)/sq(sigma*(.57f+.65f*lum));
    float power=.30f+.86f*sq(lum);
    return power*(.75f+.25f*cos(h*549.f+3.f*t))*(exp(-r2)+.108f*exp(-r2*.065f)+.014f*exp(-r2*.009f));
}
static float3 stars(float2 p,float t){
    return (.69f*star(p*32.f,t,.022f,.62f)+.37f*star(p*74.f+5.f,-t,.029f,.71f))*ice
         + float3(.53f,.43f,1.f)*.23f*star(p*129.f+14.3f,t,.041f,.76f);
}
// A gradual shoulder protects the hue of very bright blue and violet light.
static float3 expose(float3 x) {
    float3 c=1.f-exp(-max(0.f,x));
    c.r=min(c.r,mix(c.g,c.b,mix(.695f,.265f,smoothstep(.67f,.95f,c.r))));
    c.g=min(c.g,mix(c.r,c.b,mix(.378f,.16f,smoothstep(.58f,.95f,c.g))));
    return .972f*saturate(c);
}

// Static high-dynamic-range sky environment. The moving camera samples
// mip levels according to the local magnification of the virtual lens.
constexpr sampler skys(coord::normalized,address::clamp_to_edge,filter::linear,mip_filter::linear);
constexpr sampler vol(coord::normalized,address::repeat,filter::linear);
static float3 skyAt(texture2d<float> sky, float2 p, float lod=0.f){
    return sky.sample(skys,.5f+p*float2(.5f,.75f),level(lod)).xyz;
}
static float4 gasAt(texture3d<float> field,float3 p){
    return field.sample(vol,p,level(0));
}
static float3 uvw(float2 p,float depth){return float3(p,depth);}
static float gridHash(uint3 s){
    uint a=s.x*1597334677u+s.y*3812015801u+s.z*2798796415u;
    a=(a^(a>>16))*0x7feb352du;
    a=(a^(a>>15))*0x846ca68bu;
    return float(a^(a>>16))*2.32830643654e-10f;
}
static float grid(float3 p,uint freq){
    float3 q=p*float(freq);
    float3 f=fract(q);
    f=f*f*f*(f*(6.f*f-15.f)+10.f);
    uint3 lo=uint3(floor(q))&(freq-1),hi=(lo+1)&(freq-1);
    return mix(mix(mix(gridHash(lo),gridHash(uint3(hi.x,lo.yz)),f.x),
                   mix(gridHash(uint3(lo.x,hi.y,lo.z)),gridHash(uint3(hi.xy,lo.z)),f.x),f.y),
               mix(mix(gridHash(uint3(lo.xy,hi.z)),gridHash(uint3(hi.x,lo.y,hi.z)),f.x),
                   mix(gridHash(uint3(lo.x,hi.yz)),gridHash(hi),f.x),f.y),f.z);
}
kernel void bakeVolume(texture3d<float,access::write> tex [[texture(0)]],uint3 pix [[thread_position_in_grid]]){
    float3 p=(float3(pix)+.5f)/float(tex.get_width());
    float4 fb=0.f;
    float3 q=p;
    float a=.52f;
    for(uint layer=0;layer<6;layer++){
        float n=grid(q,4u<<layer);
        float m=grid(q.zxy+.5341f,4u<<layer);
        fb+=a*float4(n,m,1.f-abs(2.f*n-1.f),sq(1.f-abs(2.f*m-1.f)));
        q=q.yzx+float3(.175f,.315f,.647f);
        a*=.525f;
    }
    tex.write(saturate(fb),pix);
}
static float fractal(float2 p,int layers,float decay) {
    float n=0.f,a=1.f-decay;
    for(int k=0;k<layers;k++){
        n+=a*n2(p);
        p=float2(1.721f*p.x-1.13f*p.y,1.13f*p.x+1.721f*p.y)+float2(17.63f,24.16f);
        a*=decay;
    }
    return n;
}
// Vary the core, soft wings and diffraction pattern with stellar flux.
static float3 pointLights(float2 p,float scale,float density,float radius,float seed){
    float2 q=p*scale+seed*17.f, id=floor(q);
    float rnd=hash(id+seed);
    if(rnd<1.f-density) return 0.f;
    float f=(rnd-1.f+density)/density;
    float2 d=(fract(q)-.5f-.78f*(float2(hash(id-19.1f),hash(id+47.54f))-.5f))/scale;
    float size=radius*(.52f+.48f*sq(f));
    float2 x=d/size;
    float r2=dot(x,x);
    float3 tint=mix(float3(.42f,.58f,1.f),float3(.91f,.83f,1.f),hash(id+72.f));
    float rays=0.f;
    if(scale<40.f){
        float2 k=rotate(x,-.19f);
        rays=.28f*(bell(k.x*1.6f)*bell(k.y/10.f)+bell(k.y*1.6f)*bell(k.x/15.f));
    }
    return tint*(.13f+1.7f*f*f*f)*(exp(-r2*1.1f)+.21f*exp(-r2*.117f)+.039f*exp(-r2*.014f)+rays);
}
kernel void bakeSky(texture2d<float,access::write> tex [[texture(0)]],uint2 pix [[thread_position_in_grid]]){
    float2 p=(float2(pix)+.5f-float2(tex.get_width(),tex.get_height())*.5f)/2304.f;
    float2 q=rotate(p,.39f);
    float2 flow=float2(fractal(q*5.3f+41.f,7,.55f),fractal(q*4.2f+14.f,6,.52f))-.48f;
    float2 uv=q+flow*.185f;
    float raw=fractal(uv*12.3f+34.f,9,.60f);
    float lace=fractal(q*39.f+flow*2.35f+raw*.94f,7,.61f);
    float dust=fractal(float2(uv.x,uv.y*1.21f)*8.31f+lace*.87f+12.f,9,.60f);
    float h=uv.y+.03f*sin(uv.x*7.25f)+.015f;
    float band=bell(h/.17f), disk=bell(h/.054f);
    float opacity=smoothstep(.29f,.71f,dust+.21f*(raw-.51f));
    float extinction=exp(-4.3f*opacity*bell((h+.035f*(lace-.51f))/.05f));
    float fire=pow(saturate(raw+.38f*(lace-.51f)),2.3f);
    float3 palette=mix(float3(.19f,.36f,1.f),float3(.62f,.20f,.95f),smoothstep(-.40f,.43f,uv.x+.37f*flow.y));
    float3 glow=palette*(.09f+.82f*band)*(.08f+fire)*extinction;
    glow+=(.24f+.73f*ice)*disk*extinction*(.14f+.85f*fire);
    glow+=palette*pow(lace,4.f)*(.26f+.65f*band);
    float3 grains=pointLights(p,172.f,.53f,.00048f,.65f)+.6f*pointLights(p,324.f,.61f,.00036f,.2f);
    float3 deep=pointLights(p,79.f,.67f,.00060f,4.64f);
    float3 close=pointLights(p,30.f,.31f,.000968f,7.85f)+pointLights(p,12.f,.13f,.00140f,9.1f);
    float grain=gridHash(uint3(pix,8))-.5f;
    glow+=((.28f+band*1.7f)*grains+deep*.94f)*extinction+close;
    glow*=1.f+grain*(.08f+.19f*band);
    tex.write(float4(glow,1.f),pix);
}

// SCENE

kernel void renderCosmos(texture2d<float,access::write> luma [[texture(0)]],
                         texture2d<float,access::write> chroma [[texture(1)]],
#ifdef RIBBON
                         texture2d<float> surface [[texture(2)]],
#else
                         texture2d<float> sky [[texture(2)]],
                         texture3d<float> field [[texture(3)]],
#endif
#ifdef DUST
                         texture2d<float> rays [[texture(4)]],
#endif
                         constant float &phase [[buffer(0)]],
                         uint2 block [[thread_position_in_grid]]) {
    float2 size=float2(luma.get_width(),luma.get_height());
    const float scale=65535.f/64.f;
    float2 cbcr=0.f;
    for(uint j=0;j<2;j++) for(uint k=0;k<2;k++) {
        uint2 dst=block*2+uint2(k,j);
        float2 p=(float2(dst)+.5f-.5f*size)/size.y;
        float t=phase*tau;
#ifdef RIBBON
        float3 c=expose(scene(p,t,surface.read(dst)));
#elif defined(DUST)
        float4 weather=rays.sample(skys,(float2(dst)+.5f)/size,level(0));
        float3 c=expose(scene(p,t,sky,field,weather));
#else
        float3 c=expose(scene(p,t,sky,field));
#endif
        float l=dot(c,float3(.2126f,.7152f,.0722f));
        luma.write(float4(round(64.f+876.f*l)/scale),dst);
        cbcr+=(c.br-l)/float2(1.8556f,1.5748f);
    }
    chroma.write(float4(round(512.f+224.f*cbcr)/scale,0.f,1.f),block);
}
