#define DUST 1
// Emitter and interstellar dust along a gently orbiting camera ray.
// Transmittance is integrated front to back. Turbulence is sampled at
// progressively smaller scales in a moving three-dimensional volume.
static float3 giant(float2 p,float2 xy,float size,float phase) {
    float2 q=rotate((p-xy)/size,-.18f);
    float r=length(q);
    float light=1.f+.14f*sin(phase);
    float rays=bell(q.x/.00041f)*bell(q.y/.018f)+bell(q.y/.00041f)*bell(q.x/.021f);
    float2 d=rotate(q,.7854f);
    rays+=.25f*(bell(d.x/.00036f)*bell(d.y/.009f)+bell(d.y/.00036f)*bell(d.x/.009f));
    return light*(float3(.34f,.44f,1.f)*(.18f*bell(r/.046f)+.52f*bell(r/.009f))+
                  ice*(1.09f*rays+3.f*bell(r/.00152f)+1.14f*bell(r/.0031f)));
}
kernel void integrateCloud(texture3d<float> field [[texture(0)]],
                           texture2d<float,access::write> rays [[texture(1)]],
                           constant float &phase [[buffer(0)]], uint2 px [[thread_position_in_grid]]){
    float2 size=float2(rays.get_width(),rays.get_height());
    float2 p=((float2(px)+.5f)/size-.5f)*float2(3024.f/1964.f,1.f);
    float t=tau*phase;
    float2 orbit=turn(t);
    float2 q=rotate(p,.415f);
    float2 v=p+.008f*orbit;
    float2 view=q+.020f*orbit;
    float2 drift=.018f*turn(2.f*t+.4f);
    float3 motion=float3(drift,.024f*sin(t));
    float3 glow=0.f;
    float trans=1.f;
    float2 lightA=float2(-.271f,.034f)+.011f*orbit;
    float2 lightB=float2(.26f,-.056f)+.019f*turn(t+1.f);
    float side=smoothstep(-.41f,.35f,q.x+q.y*.44f);
    float3 azure=float3(.103f,.36f,1.f);
    float3 purple=float3(.49f,.117f,.98f);
    // The more diffuse background gas scatters light from both star groups.
    float offset=.071f*sin(view.x*6.f)+.036f*sin(view.x*12.f+1.1f);
    float3 coarse=gasAt(field,float3(view*.85f, .315f+.032f*cos(t))).xyz-.50f;
    float3 projected=float3(view*1.15f,.541f)+.19f*coarse+motion;
    float4 fold=gasAt(field,projected);
    float wave=view.y+offset+coarse.x*.43f+.067f*(fold.g-.5f);
    float volume=bell((wave-.017f)/.244f);
    float2 camera=.088f*orbit;
    // Short, fixed samples prevent temporal grain in the translucent gas.
    for(int i=0;i<16;i++){
        float z=(float(i)+.5f)/16.f;
        float2 xy=q+(z-.58f)*camera;
        float3 pos=float3(xy*float2(.67f,.85f),z*.29f)+float3(.37f,.68f,.16f);
        float3 warp=pos+coarse*.13f+motion*.69f;
        float4 base=gasAt(field,warp);
        float4 small=gasAt(field,pos*3.67f+.25f*(base.gbr-.5f)+.62f*motion);
        float4 eddies=gasAt(field,pos*12.4f+.36f*(small.rga-.45f)+.98f*motion);
        float ridge=base.r+.45f*(small.g-.5f)+.254f*(eddies.b-.62f);
        float region=bell((z-.59f)/.29f)*volume;
        float concentration=saturate(1.60f*(ridge-.24f));
        float scatter=region*(.32f+.68f*base.a)*sq(concentration);
        float dust=1.04f*sq(smoothstep(.42f,.87f,base.g+.28f*(small.r-.5f)+.17f*(eddies.g-.5f)));
        float foreground=(1.f-smoothstep(.24f,.53f,z))*dust;
        float la=1.f/(1.f+sq(length(xy-lightA)*6.5f)+sq((z-.68f)*4.3f));
        float lb=1.f/(1.f+sq(length(xy-lightB)*5.4f)+sq((z-.58f)*5.2f));
        float3 tint=mix(azure,purple,saturate(side+.66f*(small.r-.5f)+.76f*coarse.z));
        float3 radiance=(tint*(.21f+.71f*base.b)+.19f*ice*sq(base.a))*(.31f+3.36f*la+2.28f*lb);
        glow+=trans*1.25f*scatter*radiance*(.38f+.73f*small.b);
        trans*=exp(-1.25f*(.31f*scatter+.47f*foreground+.028f*dust));
    }
    rays.write(float4(glow,trans),px);
}
static float3 scene(float2 p,float t,texture2d<float> sky,texture3d<float> field,float4 weather){
    float2 orbit=turn(t);
    float2 q=rotate(p,.415f);
    float2 v=p+.008f*orbit;
    float2 view=q+.020f*orbit;
    float3 far=skyAt(sky,v)*.85f+float3(.008f,.006f,.027f);
    far+=giant(v,float2(-.262f,.15f),1.55f,3.f*t)+giant(v,float2(.243f,-.151f),1.19f,2.f*t+1.7f);
    far+=giant(v,float2(.35f,-.16f),.92f,2.f*t)+giant(v,float2(.06f,.127f),.84f,t);
    float3 motion=float3(.018f*turn(2.f*t+.4f),.024f*sin(t));
    float3 coarse=gasAt(field,float3(view*.85f,.315f+.032f*cos(t))).xyz-.50f;
    float4 fold=gasAt(field,float3(view*1.15f,.541f)+.19f*coarse+motion);
    float side=smoothstep(-.41f,.35f,q.x+q.y*.44f);
    float3 azure=float3(.112f,.37f,1.f);
    float3 purple=float3(.526f,.136f,1.f);
    float3 col=weather.rgb+far*weather.a;
    // The nearby sheet has sharper, backlit structure than the diffuse
    // interior. Its brightest ridges remain visible against dark pockets.
    float2 fore=q-.038f*turn(t+.7f);
    float3 g=float3(fore*.99f,float(.62f+.012f*cos(t)))+.18f*coarse+.04f*fold.gbr;
    float4 b=gasAt(field,g);
    float4 c=gasAt(field,g*3.72f+.38f*(b.gbr-.5f)+.53f*motion);
    float4 d=gasAt(field,g*13.2f+.62f*(c.rgb-.5f)+motion);
    float4 fines=gasAt(field,g*29.7f+.87f*(d.gra-.51f));
    float h=fore.y+.12f*sin(4.48f*fore.x+.29f)+.046f*sin(8.39f*fore.x-.16f);
    float ridge=.32f*(b.r-.5f)+.16f*(c.g-.5f)+.058f*(d.a-.42f)+.021f*(fines.y-.5f);
    float depth=abs(h)-.222f+ridge;
    float3 tint=mix(azure,purple,saturate(side+ridge*2.9f+.22f*b.b));
    float light=(.25f+1.11f*sq(c.b)+.46f*d.b)*(.33f+.74f*bell(q.x/.56f));
    float rim=.31f*bell(depth/.059f)+.42f*bell((depth+.024f)/.018f)+.36f*bell((depth+.021f)/.0053f);
    float opaque=smoothstep(-.065f,.075f,depth);
    col=mix(col,float3(.005f,.004f,.022f)+tint*(.026f+.149f*sq(c.r)+.092f*b.a),opaque*.92f);
    col+=light*(tint+.16f*ice)*rim*(.28f+.78f*d.b+.41f*fines.w);
    col+=stars(p-.005f*orbit,t)*.93f;
    col+=giant(p,float2(-.485f,-.217f),.72f,3.f*t)+giant(p,float2(-.223f,.068f),.89f,2.f*t);
    // Newly formed stars in front of the dust, with a halo that illuminates
    // the fine structure in the vicinity of each cluster.
    float2 u=p-.014f*orbit;
    float A=length(u-float2(-.21f,.103f)),B=length(u-float2(.215f,-.133f));
    float clump=bell(A/.12f)+bell(B/.089f);
    float filament=saturate(.14f+.51f*d.a+.54f*fines.r+.23f*c.g);
    col*=.81f+.54f*sq(filament);
    col+=ice*clump*(.19f+.28f*sq(filament))+(.68f*ice+.40f*violet)*
         (.42f+1.68f*clump)*star(u*90.f+73.f,t,.041f,.54f);
    col+=giant(u,float2(-.209f,.102f),1.78f,t)+giant(u,float2(.215f,-.133f),1.52f,2.f*t);
    col+=giant(u,float2(-.179f,.128f),.72f,2.f*t+1.f)+giant(u,float2(.248f,-.154f),.78f,t)
       +giant(u,float2(-.097f,.174f),.91f,3.f*t+.48f);
    return col;
}
