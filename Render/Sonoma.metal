#include <metal_stdlib>
using namespace metal;

// Two bands of violet and blue. Luminance models the folds, while the source
// chroma moves the light between bands, keeping similarly bright layers distinct.
static float3 grade(float y, float2 chroma, float2 uv, float t, bool dark) {
    float b = chroma.x, r = chroma.y;
    float light = .5f+.5f*cos(6.2831853f*t+uv.x*3.5f-uv.y);
    float q = smoothstep(-.26f,.29f, 1.36f*r-.65f*b+.15f*light-.045f);
    float slope = .5f+.5f*sin(6.2831853f*t-4.f*uv.y+.8f);
    float violet = dark ? .12f+.84f*smoothstep(-.24f,.25f,-.82f*b+.68f*r+.14f*slope) : q;
    float value = dark ? y*1.08f-.03f+(.18f*r+.06f*b) : y*.99f+.08f+.13f*r+.16f*b;
    float v = clamp(value,0.f,1.f);
    float3 a = dark ? mix(float3(4,4,25),float3(13,4,30),violet) : mix(float3(17,21,92),float3(36,10,92),violet);
    float3 m = dark ? mix(float3(20,17,117),float3(67,11,143),violet) : mix(float3(44,67,218),float3(122,39,226),violet);
    float3 h = dark ? mix(float3(50,62,242),float3(133,46,232),violet) : mix(float3(112,153,255),float3(187,136,255),violet);
    float3 top = dark ? mix(float3(148,168,255),float3(189,145,255),violet) : mix(float3(202,219,255),float3(225,205,255),violet);
    float3 rgb = a+(m-a)*smoothstep(.02f,.44f,v)
                  +(h-m)*smoothstep(.22f,.735f,v)
                  +(top-h)*smoothstep(.53f,.98f,v);
    return saturate(rgb*(.946f+.054f*light)/255.f);
}
kernel void tint(texture2d<float,access::read> src [[texture(0)]],
                 texture2d<float,access::write> luma [[texture(1)]],
                 texture2d<float,access::write> chroma [[texture(2)]],
                 texture2d<float,access::read> inputUV [[texture(3)]],
                 constant float &phase [[buffer(0)]],
                 constant uint &dark [[buffer(1)]],
                 uint2 block [[thread_position_in_grid]]) {
    if(block.x>=chroma.get_width()||block.y>=chroma.get_height()) return;
    float2 size = float2(luma.get_width(),luma.get_height());
    const float scale = 65535.f/64.f;
    float2 cbcr=0.f;
    float2 sourceUV = (inputUV.read(block).rg*scale-512.f)/896.f;
    for (uint yy=0;yy<2;yy++) for(uint xx=0;xx<2;xx++){
        uint2 dst=block*2+uint2(xx,yy);
        float2 uv=(float2(dst)+.5f)/size;
        float y=(src.read(dst).r*scale-64.f)/876.f;
        float3 c=grade(y,sourceUV,uv,phase,dark!=0);
        float v=dot(c,float3(.2126f,.7152f,.0722f));
        luma.write(float4(round(64.f+876.f*v)/scale),dst);
        cbcr += (c.br-v)/float2(1.8556f,1.5748f);
    }
    chroma.write(float4(round(512.f+224.f*cbcr)/scale,0.f,1.f),block);
}
