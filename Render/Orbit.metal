#include <metal_stdlib>
using namespace metal;

// One revolution in an Earth-fixed frame. Right-handed XYZ axes point to
// Greenwich on the equator, 90° east, and the north pole. Distances are in
// Earth radii. The image is made from rays, never from a planar panorama.
constant float tau = 6.28318530718f;
constant float deg = tau/360.f;
constexpr sampler globe(coord::normalized,s_address::repeat,t_address::clamp_to_edge,
                        filter::linear,mip_filter::linear);

static float2 mapUV(float3 point) {
    return float2(0.5f + atan2(point.y,point.x)/tau,
                  0.5f - asin(clamp(point.z,-1.f,1.f))*2.f/tau);
}
static float3 hashStar(float2 cell) {
    float3 h = fract(float3(cell.xyx)*float3(.1031f,.1030f,.0973f));
    h += dot(h,h.yzx+33.33f);
    return fract((h.xxy+h.yzz)*h.zyx);
}
static float stars(float2 p,float density,float width) {
    float2 g=p*density;
    float3 rnd=hashStar(floor(g));
    float2 d=(fract(g)-mix(float2(.12f),float2(.88f),rnd.xy)) * (3024.f/density);
    float k=pow(rnd.z,6.f);
    float r=width*(.55f+.6f*k);
    float b=dot(d,d)/(r*r);
    return (.08f+.85f*k)*(exp(-b)+.065f*exp(-.14f*b));
}

static float3 orbitPixel(float2 uv,float aspect,float a,
    texture2d<float> terrain, texture2d_array<float> night, texture2d<float> clouds) {
    const float radius=1.61f;
    const float focal=1.58f;
    const float roll=21.6f*deg;
    const float tilt=7.f*deg;
    const float yaw=-28.f*deg;
    const float pitch=acos(1.f/radius)+.055f;
    float longitude=a-73.f*deg;
    // Incline the orbital plane about a line of nodes. The camera turns with
    // the local horizontal so its horizon stays stable underneath the icons.
    float node=-110.f*deg;
    float3 p=float3(cos(node),sin(node),0.f);
    float3 v=float3(-sin(node)*cos(tilt),cos(node)*cos(tilt),sin(tilt));
    float3 normal=p*cos(longitude-node)+v*sin(longitude-node);
    float3 east=normalize(float3(-normal.y,normal.x,0.f));
    float3 north=cross(normal,east);
    float3 along=cos(yaw)*north+sin(yaw)*east;
    float3 right=cross(along,normal);
    float2 xy=float2(uv.x-.5f,(.5f-uv.y)/aspect);
    float2 q=float2(dot(xy,float2(cos(roll),sin(roll))),dot(xy,float2(-sin(roll),cos(roll))));
    float3 ray=normalize(float3(q.x,focal*cos(pitch)+q.y*sin(pitch),q.y*cos(pitch)-focal*sin(pitch)));
    float3 dir=ray.x*right+ray.y*along+ray.z*normal;
    float3 observer=normal*radius;
    float proj=-ray.z*radius;
    float delta=1.f+proj*proj-radius*radius;
    float limb=0.5f*delta;
    float sunX=.93f+.031f*sin(a);
    float sunDist=uv.x-sunX;
    float nearSun=exp(-4.5f*sunDist*sunDist);
    float shimmer=.60f+.40f*cos(a*2.f);
    float3 c;
    if(delta<0.f) {
        // Very faint solar scatter beyond the atmosphere and a distant star field.
        float2 sky=2.4f*dir.xy/(1.f+dir.z);
        float st=stars(sky,39.f,1.17f)*.61f+stars(sky,88.f,.72f)*.23f;
        c=float3(.0008f,.002f,.008f)+float3(.82f,.88f,1.f)*st;
        c+=float3(.007f,.014f,.042f)*exp(limb*14.f);
    } else {
        float incidence=sqrt(delta);
        float3 point=normalize(observer+(proj-incidence)*dir);
        float2 coord=mapUV(point);
        float footprint=clamp((proj-incidence)/max(.025f,incidence),.2f,50.f);
        float lod=max(0.f,log2(footprint*.54f));
        float3 land=terrain.sample(globe,coord,level(lod)).rgb;
        // Each quadrant of the northern VIIRS map has 32 pixels of
        // overscan at either side, filled from the neighboring tile.
        float x=fract(coord.x)*4.f;
        uint tile=uint(x)%4;
        float2 lightUV=float2((fract(x)*10800.f+32.f)/10864.f,coord.y*2.f);
        float nightLOD=clamp(log2(.98f*footprint),0.f,4.f);
        float lights=night.sample(globe,lightUV,tile,level(nightLOD)).r;
        float glow=night.sample(globe,lightUV,tile,level(min(4.f,nightLOD+2.75f))).r;
        float luminous=pow(lights,1.04f)*.775f+.115f*glow;
        float earth=dot(land,float3(.32f,.55f,.13f));
        float dry=smoothstep(-.028f,.05f,land.g-land.b+.3f*land.r);
        float3 sea=float3(.009f,.040f,.125f)+float3(.045f,.125f,.26f)*land.b;
        float3 rock=float3(.019f,.043f,.100f)+float3(.17f,.225f,.355f)*pow(earth,.86f);
        c=mix(sea,rock,dry);
        // The clouds occupy a second shell 9 km above the surface. Their
        // displacement relative to the lights follows the camera ray.
        float3 cloudP=normalize(observer+(proj-sqrt(delta+.002828f))*dir);
        float2 cloudUV=mapUV(cloudP);
        float cover=clouds.sample(globe,cloudUV,level(max(0.f,lod-.9f))).r;
        float shadow=clouds.sample(globe,coord+float2(.00065f,-.00018f),level(lod+.45f)).r;
        float veil=smoothstep(.03f,.95f,cover);
        c*=1.f-shadow*.32f;
        c+=float3(1.17f,1.08f,1.f)*luminous*exp(-1.72f*veil);
        c=mix(c,float3(.58f,.72f,.93f),.64f*veil);
        float air=exp(-3.7f*incidence);
        float scatter=.37f+.63f*nearSun;
        c=mix(c,float3(.077f,.245f,.66f)*scatter,.81f*air);
        c+=float3(.038f,.085f,.185f)*exp(-2.6f*incidence)*(.5f+nearSun);
    }
    // Blue atmospheric limb and a restrained white point on the sunward rim.
    float rim=abs(limb);
    float3 band=float3(.04f,.11f,.85f)*exp(-rim*138.f) +
                float3(.17f,.52f,.89f)*exp(-rim*470.f);
    c+=band*(.72f+.28f*nearSun);
    c+=float3(.097f,.179f,.34f)*nearSun*exp(-rim*28.f)*shimmer;
    float2 sparkle=float2(sunDist,limb*3.3f);
    float flare=exp(-dot(sparkle,sparkle)*365.f)+
                .98f*exp(-sunDist*sunDist*2070.f-rim*520.f);
    c+=float3(.78f,.79f,1.f)*shimmer*flare*mix(.41f,1.f,smoothstep(-.001f,.002f,-limb));
    return saturate(c);
}

kernel void renderOrbit(texture2d<float,access::write> luma [[texture(0)]],
                        texture2d<float,access::write> chroma [[texture(1)]],
                        texture2d<float> terrain [[texture(2)]],
                        texture2d_array<float> night [[texture(3)]],
                        texture2d<float> clouds [[texture(4)]],
                        constant float &phase [[buffer(0)]],
                        uint2 block [[thread_position_in_grid]]) {
    float2 size=float2(luma.get_width(),luma.get_height());
    const float scale=65535.f/64.f;
    float2 cbcr=0.f;
    for(uint j=0;j<2;j++) for(uint k=0;k<2;k++){
        uint2 dst=block*2+uint2(k,j);
        float3 c=orbitPixel((float2(dst)+.5f)/size,size.x/size.y,phase*tau,terrain,night,clouds);
        float l=dot(c,float3(.2126f,.7152f,.0722f));
        luma.write(float4(round(64.f+876.f*l)/scale),dst);
        cbcr+=(c.br-l)/float2(1.8556f,1.5748f);
    }
    chroma.write(float4(round(512.f+224.f*cbcr)/scale,0.f,1.f),block);
}
