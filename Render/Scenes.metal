#include <metal_stdlib>
using namespace metal;
using Color = float3;
constant float tau = 6.28318530718f;
static float wave(float phase) { return .5f+.5f*cos(phase); }
static float bell(float x) { return exp(-x*x); }
static float pool(float2 p,float2 center,float2 scale) { float2 d=(p-center)/scale;return exp(-dot(d,d)); }
static float ramp(float a, float b, float y) { return smoothstep(a,b,y); }
static float cut(float d,float px) { return smoothstep(-px,px,d); }

// Violet twilight over low, layered indigo hills.
static Color ember(float2 uv, float t, float px){
    float x=uv.x,y=uv.y;
    float sx=x+.12f*sin(t);
    float nx=x+.18f*sin(t-.2f);
    float a=.35f+.25f*cos(t-.48f);
    float sun=.34f+.34f*sin(t+.3f);
    float heat=.5f+.5f*cos(t+.87f);
    Color sky=mix(Color(19,30,117),Color(98,71,224),ramp(-.07f,.42f,y+.14f*sx));
    sky=mix(sky,Color(172,134,249),ramp(.15f,.52f,y+.18f*x+.041f*cos(t)));
    sky+=Color(38,24,5)*pool(uv,float2(sun,.38f),float2(.49f,.39f));
    float d=y-(.03f+.28f*sx+.134f*sin(3.9f*sx+.53f)+.025f*cos(t));
    Color c=mix(sky,mix(Color(94,56,221),Color(156,122,245),ramp(.0f,.27f,d)),(.40f+.22f*heat)*cut(d,px));
    float line=.36f+.111f*cos(3.77f*sx+.07f)-.20f*sx+.038f*cos(t+.2f);
    d=y-line;
    Color glow=mix(Color(99,56,221),Color(149,133,251),ramp(.01f,.27f,d));
    glow+=Color(54,51,5)*pool(uv,float2(sun,.49f),float2(.26f,.16f));
    glow=mix(glow,Color(65,106,255),.73f*bell((d-.009f)/.15f)*ramp(.37f,.95f,x));
    c=mix(c,glow,cut(d,px));
    float line2=.46f+.145f*sin(4.f*sx-1.27f)+.09f*sx+.035f*sin(2*t+.6f);
    d=y-line2;
    Color fire=mix(Color(98,43,209),Color(36,17,113),ramp(-.04f,.31f,d));
    fire+=Color(51,38,43)*bell((x-sun)/.32f)*bell(d/.134f);
    fire=mix(fire,Color(28,24,108),.80f*ramp(.03f,.55f,sx)*ramp(.16f,.51f,d));
    c=mix(c,fire,cut(d,px));
    float line3=.73f-.23f*nx+.115f*sin(4.2f*nx+.27f)+.045f*cos(t);
    d=y-line3;
    Color haze=mix(Color(52,23,135),Color(12,27,111),ramp(.015f,.29f,d));
    haze=mix(haze,Color(144,93,246),.94f*bell((nx-.51f)/.27f)*bell((d+.01f)/.118f));
    c=mix(c,haze,cut(d,px));
    float front=.73f+.21f*nx-.079f*cos(4.8f*nx-1.46f)+.055f*cos(t+.59f);
    d=y-front;
    Color violet=mix(Color(38,44,158),Color(7,10,55),ramp(-.03f,.30f,d));
    violet+=Color(22,32,79)*bell(d/.105f)*bell((x-a)/.32f);
    c=mix(c,violet,cut(d,px));
    return c*mix(Color(.85f,.74f,.94f),Color(1,1,1),heat);
}
// A stack of backlit ridges. Camera travel, fog and rim lighting follow
// separate periodic paths. Lines at each depth have a different parallax.
static float shelf(float x,float mid,float width){
    float u=clamp(.5f+(x-mid)/(width*2),0.f,1.f);
    return u*u*(3.f-2.f*u);
}
static float stone(float x,float seed) {
    return .012f*sin(19*x+seed) + .0052f*sin(48*x+seed*2.27f)
         + .0027f*sin(93*x-seed*4.8f) + .001f*sin(146*x+seed*6.f);
}
// A fixed celestial field. Only the luminosity of each star changes.
static float3 starRandom(float2 cell) {
    float3 h=fract(float3(cell.xyx)*float3(.1031f,.1030f,.0973f));
    h+=dot(h,h.yxz+33.33f);
    return fract((h.xxy+h.yxx)*h.zyx);
}
static float starlight(float2 uv, float cells, float t) {
    float2 p=uv*float2(1.54f,1.f)*cells;
    float3 seed=starRandom(floor(p));
    float2 v=(fract(p)-.16f-.68f*seed.xy)/cells;
    float a=seed.z*seed.z;
    float size=.00029f+.00083f*a*a;
    float r2=dot(v,v)/(size*size);
    float glint=exp(-r2)+.17f*a*exp(-r2*.067f);
    return glint*(.31f+.69f*a)*(.63f+.37f*wave((2.f+floor(seed.x*4.f))*t+seed.y*tau));
}

// AURORA SKY
static Color litSky(float2 pos,float t,uint scene) {
    bool dawn=scene==5;
    if(scene==6) {
        Color air=mix(Color(38,100,245),Color(184,209,255),ramp(-.03f,.355f,pos.y+.063f*pos.x));
        float w=pos.y+.066f*pos.x+.019f*sin(4*pos.x+t)-.016f*cos(t);
        float wisps=.055f*bell((w-.162f)/.017f)+.12f*bell((w-.13f)/.04f)+.067f*bell((w-.125f)/.009f);
        return mix(air,Color(212,224,255),wisps*wave(6*pos.x+t));
    }
    float2 sun=dawn?float2(.447f+.055f*sin(t),.172f+.049f*sin(t+.3f)):
                    float2(.55f+.056f*sin(t),.228f+.039f*cos(t));
    float2 r=(pos-sun)*float2(1.54f,1.f);
    float distance=length(r);
    Color sky=dawn?mix(Color(69,59,192),Color(198,164,255),ramp(-.032f,.268f,pos.y)):
                   mix(Color(18,13,93),Color(147,40,230),ramp(-.02f,.303f,pos.y));
    sky+=Color(26,35,6)*bell(distance/.39f);
    sky=mix(sky,dawn ? Color(225,210,255):Color(201,139,255),.86f*bell(distance/.181f));
    sky=mix(sky,Color(238,232,255),.82f*bell(distance/.065f));
    float radius=dawn?.040f:.059f;
    Color disk=dawn ? Color(245,244,255) : Color(201,203,252);
    return mix(sky,disk,1.f-ramp(radius-.001f,radius+.001f,distance));
}

static Color monterey(float2 uv,float t,float px,uint scene,Color polar) {
    bool night=scene==4 || scene>=7;
    bool midnight=scene==8;
    float2 pos=uv;
    float skyHeight=midnight ? .405f : scene==6 ? .147f : scene>=5 ? .235f : 0.f;
    uv.y=(uv.y-skyHeight)/(1.f-skyHeight);
    px/=1.f-skyHeight;
    if(night) t+=.64f;
    float x=uv.x, y=uv.y;
    float swing=sin(t)+.09f*sin(2*t+.27f);
    float rise=cos(t-.58f);
    float drift=sin(t-.89f);
    float sunX=.546f+.092f*drift, sunY=.585f+.043f*cos(t);
    float2 sun=float2(sunX,sunY);
    float light=wave(t-.46f);
    float beam=pool(uv,sun,float2(.145f,.19f));
    float mist=pool(uv,sun,float2(.305f,.39f));
    float horizon=pool(uv,sun+float2(.06f,.074f),float2(.215f,.105f));
    float2 skyCenter=float2(.356f+.21f*sin(t+.1f),.02f);
    Color sky=night ? mix(Color(56,42,230),Color(43,9,124),ramp(.0f,.54f,y+.12f*x)) :
                      mix(Color(167,199,255),Color(198,151,255),ramp(.0f,.57f,y+.07f*x));
    sky+=(night?Color(7,3,13):Color(34,18,0))*pool(uv,skyCenter,float2(.35f,.38f));
    Color c=sky;
    float skyEdge=1.f;
    float u=x+.016f*swing;
    float back=.264f-.203f*shelf(u,.37f,.21f)+.205f*shelf(u,.653f,.157f)-.084f*u+.024f*cos(9*u)+.62f*stone(u,2);
    float d=y-back+.007f*rise;
    skyEdge=1.f-cut(d,px*1.4f);
    Color distant=mix(night?Color(44,20,194):Color(155,172,253),night?Color(56,18,155):Color(159,107,250),ramp(.0f,.58f,d));
    c=mix(c,distant,.78f*cut(d,px*1.4f));
    u=x+.031f*swing;
    d=y-(.32f+.18f*shelf(u,.51f,.12f)-.16f*shelf(u,.29f,.14f)-.151f*u+.020f*cos(13*u+1.f)+stone(u,5))+.012f*rise;
    skyEdge*=1.f-cut(d,px);
    Color farRock=night?Color(45,17,167):Color(155,134,249);
    c=mix(c,farRock,.56f*cut(d,px));
    // The far wall dissolves into the valley behind the opening.
    u=x+.045f*swing+.009f*rise;
    float wall=.58f-.167f*shelf(u,.513f,.099f)-.208f*shelf(u,.67f,.116f)
                   -.218f*shelf(u,.791f,.14f)-.087f*u+stone(u,7);
    d=y-wall+.017f*rise;
    skyEdge*=1.f-cut(d,px);
    Color fog=night?mix(Color(46,14,156),Color(45,9,112),ramp(.05f,.66f,d)):
                    mix(Color(149,133,255),Color(113,57,205),ramp(.0f,.58f,d));
    c=mix(c,fog,cut(d,px));
    u=x+.060f*swing+.015f*rise;
    wall=.712f-.26f*shelf(u,.59f,.122f)-.114f*shelf(u,.718f,.129f)
              -.27f*shelf(u,.825f,.123f)-.153f*u+stone(u,2.8f);
    d=y-wall+.024f*rise;
    skyEdge*=1.f-cut(d,px);
    Color right=night?mix(Color(53,12,142),Color(21,4,74),ramp(.56f,1.01f,x+.04f*rise)):
                      mix(Color(153,99,253),Color(76,75,214),ramp(.53f,1.f,x));
    right+=bell(d/.18f)*(night?Color(2,0,12):Color(17,14,6));
    c=mix(c,right,cut(d,px));
    u=x+.078f*swing+.018f*rise;
    d=y-(.814f-.118f*shelf(u,.695f,.14f)-.346f*shelf(u,.816f,.178f)-.165f*u+stone(u,4.2f))+.035f*rise;
    skyEdge*=1.f-cut(d,px);
    Color face=night?mix(Color(40,7,105),Color(22,4,75),ramp(.75f,.98f,x)):
                     mix(Color(134,62,237),Color(80,43,191),ramp(.68f,1.04f,x));
    c=mix(c,face,.57f*cut(d,px));
    c+=mist*(night?Color(24,3,7):Color(24,6,6));
    c=mix(c,night?Color(128,29,191):Color(169,78,253),.82f*horizon);
    c=mix(c,night?Color(177,97,254):Color(212,186,255),beam*(.58f+.29f*light));
    // Distant ridges in the haze at the bottom of the valley.
    for (int i=0; i<4; ++i) {
        float f=float(i);
        float xx=x+(.044f+.008f*f)*swing;
        float a=.648f+.049f*f+.037f*sin(xx*5.4f+f*.39f-1.23f)-.14f*shelf(xx,.906f-.021f*f,.17f);
        a+=.009f*cos(22*xx+.8f*f)+.24f*stone(xx,1+f)-.01f*rise;
        float alpha=ramp(.32f,.65f,x)*(.24f+.07f*f);
        Color shade=night?mix(Color(61,8,134),Color(22,4,75),f/3):mix(Color(125,26,241),Color(64,12,199),f/3);
        c=mix(c,shade,alpha*cut(y-a,px));
    }
    // The near side has long terraces and a steep drop into the pool of light.
    u=x+.088f*swing+.012f*rise;
    float cliff=.05f+.126f*u+.076f*shelf(u,.114f,.103f)+.088f*shelf(u,.25f,.083f)
               +.091f*shelf(u,.365f,.099f)+.244f*shelf(u,.456f,.098f)
               +.097f*shelf(u,.59f,.141f)+.059f*shelf(u,.76f,.16f)+.65f*stone(u,3)-.015f*rise;
    d=y-cliff;
    skyEdge*=1.f-cut(d,px);
    Color edge=night?mix(Color(77,25,142),Color(35,6,83),ramp(.0f,.24f,d)):
                     mix(Color(135,82,243),Color(79,20,185),ramp(.0f,.27f,d));
    edge+=mist*(night?Color(31,6,28):Color(41,20,8));
    edge=mix(edge,night?Color(26,5,70):Color(71,21,181),.93f*ramp(.48f,.83f,u));
    edge+=bell(d/.034f)*(night?Color(8,2,7):Color(15,11,8))*light;
    c=mix(c,edge,cut(d,px));
    float ledge=.136f+.173f*u+.058f*shelf(u,.102f,.106f)+.132f*shelf(u,.315f,.146f)
                +.247f*shelf(u,.462f,.103f)+.124f*shelf(u,.731f,.167f)+.53f*stone(u,1.5f)-.016f*rise;
    d=y-max(ledge,cliff+.014f);
    Color side=night?mix(Color(52,12,111),Color(31,6,73),ramp(.025f,.2f,d)):
                     mix(Color(131,41,227),Color(77,16,181),ramp(.02f,.25f,d));
    c=mix(c,side+beam*(night?Color(19,3,13):Color(24,10,20)),cut(d,px));
    u=x+.104f*swing+.013f*rise;
    d=y-(.258f+.2f*u+.087f*shelf(u,.13f,.104f)+.068f*shelf(u,.291f,.094f)
             +.21f*shelf(u,.461f,.116f)+.084f*shelf(u,.681f,.15f)+.53f*stone(u,2.38f)-.03f*rise);
    Color middle=night?mix(Color(40,9,91),Color(26,5,63),ramp(.15f,.63f,u)):
                       mix(Color(106,35,224),Color(64,20,171),ramp(.1f,.63f,u));
    c=mix(c,middle,cut(d,px));
    u=x+.124f*swing;
    float nearLine=.447f+.325f*u+.098f*shelf(u,.22f,.10f)+.155f*shelf(u,.437f,.141f)
                  +.037f*shelf(u,.57f,.109f)-.205f*shelf(u,.883f,.201f)+.53f*stone(u,7.7f)-.047f*rise;
    d=y-nearLine;
    Color lower=night?mix(Color(34,7,74),Color(18,2,47),ramp(.15f,.74f,u)):
                      mix(Color(72,17,190),Color(44,16,149),ramp(.13f,.72f,u));
    lower+=bell(d/.19f)*bell((x-.37f)/.26f)*(night?Color(5,1,9):Color(14,3,28));
    c=mix(c,lower,cut(d,px));
    u=x+.154f*swing+.015f*rise;
    d=y-(.603f+.448f*u+.090f*shelf(u,.357f,.123f)+.031f*sin(7*u)-.32f*shelf(u,.883f,.24f)-.06f*rise);
    Color near=night?mix(Color(21,5,57),Color(10,2,31),ramp(.03f,.33f,d+.15f*x)):
                     mix(Color(51,18,157),Color(25,19,99),ramp(.0f,.36f,d+.17f*x));
    c=mix(c,near,cut(d,px));
    u=x+.179f*swing;
    d=y-(.778f+.45f*u+.145f*shelf(u,.372f,.14f)+.017f*sin(14*u)-.05f*rise);
    Color bottom=night?Color(12,3,34):Color(26,16,98);
    c=mix(c,bottom,cut(d,px));
    c*=mix(Color(.82f,.86f,.96f),Color(1,1,1),light);
    if(scene<5) return c;
    float v=dot(c,Color(.24f,.56f,.20f))/255.f;
    float h=ramp(-.11f,.95f,y);
    if(midnight){
        float level=ramp(.0f,.36f,v);
        Color stone=mix(Color(4,3,23), Color(27,28,109),level);
        stone+=Color(6,18,43)*mist+Color(48,9,71)*horizon;
        stone+=Color(7,8,26)*beam*wave(t);
        c=mix(c*.48f,stone,.72f);
        c=mix(c,polar,skyEdge);
    } else if (scene==6) {
        Color blue=mix(Color(10,31,118),Color(58,123,247),ramp(.045f,.52f,v));
        blue=mix(blue,Color(180,207,255),ramp(.425f,.84f,v));
        c=mix(c,blue,.78f)+Color(13,8,11)*mist;
    } else if (scene==5) {
        c=mix(Color(22,9,100),c*Color(1.11f,.91f,1.f),.92f);
        c+=Color(22,9,1)*bell((x-.43f)/.235f)*(1.f-h);
    } else {
        c=mix(c*Color(1.24f,1.22f,1.16f),Color(98,26,214),.44f*(1.f-h));
        c+=Color(9,6,2)*mist;
    }
    if(!midnight) {
        float skyMask=skyEdge;
        if(scene!=6) {
            float2 key=scene==5 ? float2(.447f+.055f*sin(t),.172f+.049f*sin(t+.3f)) :
                                 float2(.55f+.056f*sin(t),.228f+.039f*cos(t));
            float scatter=pool(pos,key,float2(.165f,.14f));
            c=mix(c,scene==5?Color(226,200,255):Color(198,130,255),.71f*scatter);
        }
        c=mix(c,litSky(pos,t,scene),skyMask);
    }
    // Keep the bright scattering around the sun and aurora inside the
    // cool palette, including the softest parts of the violet highlights.
    c=clamp(c,0.f,255.f);
    c.r=min(c.r,mix(c.g,c.b,.63f));
    c.g=min(c.g,mix(c.r,c.b,.43f));
    return c;
}
kernel void landscape(texture2d<float,access::write> luma [[texture(0)]],
                      texture2d<float,access::write> chroma [[texture(1)]],
#ifdef POLAR_SKY
                      texture2d<float> atlas [[texture(5)]],
                      texture2d<float> aurora [[texture(6)]],
#endif
                      constant float &phase [[buffer(0)]],
                      constant uint &variant [[buffer(1)]],
                      uint2 block [[thread_position_in_grid]]) {
    if(block.x>=chroma.get_width()||block.y>=chroma.get_height()) return;
    float2 size = float2(luma.get_width(),luma.get_height());
    const float scale=65535.f/64.f;
    float2 cbcr=0.f;
    float t=tau*phase;
    float px=.86f/size.y;
    for(uint j=0;j<2;j++) for(uint k=0;k<2;k++){
        uint2 dst=block*2+uint2(k,j);
        float2 uv=(float2(dst)+.5f)/size;
        Color polar=0.f;
#ifdef POLAR_SKY
        if(variant==8 && uv.y<.75f) polar=polarSky(uv,t,false,atlas,aurora);
#endif
        float3 c = variant==2 ? ember(uv,t,px) : monterey(uv,t,px,variant,polar);
        c=saturate(c/255.f);
        float l=dot(c,float3(.2126f,.7152f,.0722f));
        luma.write(float4(round(64.f+876.f*l)/scale),dst);
        cbcr+=(c.br-l)/float2(1.8556f,1.5748f);
    }
    chroma.write(float4(round(512.f+224.f*cbcr)/scale,0.f,1.f),block);
}
