#include <metal_stdlib>
using namespace metal;

static inline float wave(float a) { return 0.5f+0.5f*cos(a); }
static inline float3 film(float y, float2 uv, float t) {
    // Slow, overlapping changes in the direction and hue of the light.
    const float tau = 6.28318530718f;
    float p = tau*t;
    float u = uv.x + 0.31f*uv.y;
    float theta = 3.f*p + 0.38f*sin(2.f*p)+0.74f*uv.y - 1.33f*(uv.x-0.32f);
    float f = 0.5f+0.5f*cos(theta);
    float g = wave(tau*(u*0.73f-0.16f)+2.f*p-0.37f*cos(p));
    float h = wave(3.4f*uv.y-2.6f*uv.x-2.f*p+1.4f);
    float purple = smoothstep(-0.14f,1.13f,0.68f*f+0.22f*g+0.10f*h);
    float w = wave(4.0f*u - 4.f*p - 2.3f + 0.2f*sin(p));
    y = clamp(y,0.f,1.f);
    // Define the color response in perceptual display values. Raised highlights
    // follow the filmed contours while shadows retain the black level.
    float3 ink = mix(float3(2,4,13),float3(7,2,14),purple);
    float3 low = mix(float3(6,16,46),float3(26,10,52),purple);
    float3 mid = mix(float3(15,52,119),float3(69,28,123),purple);
    float3 lit = mix(float3(51,109,193),float3(127,69,193),purple);
    float3 high = mix(float3(171,209,255),float3(207,174,255),purple);
    float3 rgb = ink + (low-ink)*smoothstep(0.016f,0.162f,y)
                   +(mid-low)*smoothstep(0.085f,0.312f,y)
                   +(lit-mid)*smoothstep(0.21f,0.49f,y)
                   +(high-lit)*smoothstep(0.375f,0.77f,y)
                   +(float3(245,245,255)-high)*smoothstep(0.685f,0.95f,y);
    float surface = smoothstep(0.06f,0.42f,y)*(1.f-smoothstep(0.42f,0.76f,y));
    rgb *= 0.90f + 0.10f*w + 0.05f*h;
    rgb += surface*(w*w)*(3.f+8.f*g)*mix(float3(0.5,1.3,1.55),float3(1.35,0.52,1.45),purple);
    return saturate(rgb/255.f);
}

kernel void tint(texture2d<float,access::sample> src [[texture(0)]],
                 texture2d<float,access::write> luma [[texture(1)]],
                 texture2d<float,access::write> chroma [[texture(2)]],
                 constant float &phase [[buffer(0)]],
                 uint2 block [[thread_position_in_grid]]) {
    if(block.x>=chroma.get_width()||block.y>=chroma.get_height()) return;
    constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 size = float2(luma.get_width(),luma.get_height());
    float sourceAspect = float(src.get_width())/float(src.get_height());
    float targetAspect = size.x/size.y;
    float2 aperture = min(float2(1.f),float2(targetAspect/sourceAspect,sourceAspect/targetAspect));
    const float scale = 65535.f/64.f;
    float2 cbcr=0.f;
    for (uint yy=0;yy<2;yy++) for(uint xx=0;xx<2;xx++){
        uint2 dst=block*2+uint2(xx,yy);
        float2 uv=(float2(dst)+0.5f)/size;
        float2 coord=(uv-0.5f)*aperture+0.5f;
        float y=(src.sample(smp,coord).r*scale-64.f)/876.f;
        float3 c=film(y,uv,phase);
        float v=dot(c,float3(0.2126f,0.7152f,0.0722f));
        luma.write(float4(round(64.f+876.f*v)/scale),dst);
        cbcr += (c.br-v)/float2(1.8556f,1.5748f);
    }
    chroma.write(float4(round(512.f+224.f*cbcr)/scale,0.f,1.f),block);
}
