// A rotating sphere, two magnetic poles and a foreshortened wind sheet.
// The magnetic dipole precesses relative to the fixed equatorial outflow.
static float3 scene(float2 p,float t,texture2d<float> sky,texture3d<float> field) {
    float2 q=rotate(p,.595f);
    float r=length(p);
    const float core=.107f;
    float spin=4.f*t+1.50f;
    float3 axis=normalize(float3(.475f*cos(spin),-.834f-.141f*sin(spin),.485f*sin(spin)-.235f));
    float2 mag=normalize(axis.xy);
    float u=dot(q,perp(mag)),v=dot(q,mag);
    float facing=axis.z*sign(v);
    float f=abs(v);
    float pulse=.5f+.5f*cos(9.f*t+.3f);
    float3 pole=mix(float3(.48f,.112f,1.f),float3(.088f,.37f,1.f),smoothstep(-.10f,.10f,v));
    float3 col=float3(.004f,.004f,.017f);
    float2 dome=rotate(p,.17f)+.012f*turn(t);
    col+=skyAt(sky,dome)*(.55f-.26f*bell(r/.27f))+stars(p,t)*.47f;
    float3 haze=gasAt(field,float3(q*.76f+.026f*turn(t),.72f)).xyz;
    float scattered=.24f+.82f*haze.z+.43f*haze.x;
    col+=mix(blue,violet,smoothstep(-.24f,.28f,q.x))*scattered*
              (.63f*bell(r/.31f)+.15f*bell(q.y/.21f)*bell(q.x/.74f));
    // Hollow outflow. A turbulent shear layer moves outwards from each pole.
    float width=.0032f+.072f*f;
    float x=u/width;
    float wave=42.f*f-14.f*t;
    float energy=(.91f+.53f*facing+.16f*pulse)*exp(-1.46f*f);
    if(abs(x)<10.f){
        float2 a=turn(16.f*f-6.f*t);
        float4 b=gasAt(field,float3(.083f*x+6.f,.15f*a));
        float4 filament=gasAt(field,float3(.25f*x+.48f*b.r, .112f*turn(wave)+.27f*b.gb));
        float warp=x+.39f*(b.y-.55f)+.24f*(filament.r-.5f);
        float knot=.62f+1.01f*sq(b.x)+.38f*filament.a;
        float cone=bell(warp*.61f)*(.49f+.64f*b.z)+.28f*bell(x*.19f);
        float sheath=bell((abs(warp)-1.45f+.33f*b.b)*4.f);
        float central=bell(warp*2.66f)*(.82f+.24f*cos(wave));
        float strandLight=pow(filament.b,3.f)*bell(x*.67f);
        col+=energy*(pole*(1.98f*cone+.82f*sheath)+ice*(2.74f*central+.69f*strandLight)+
                     (.64f*ice+pole)*bell(6.1f*warp))*knot;
    }
    // Multiple shock fronts move through the inclined equatorial outflow.
    float2 disk=rotate(q,-.046f);
    float a=atan2(disk.y/.225f,disk.x);
    float rr=length(float2(disk.x,disk.y/.225f));
    if (rr<.81f && r>core-.003f) {
        float2 path=turn(a+.8f*rr-t);
        float4 base=gasAt(field,float3(path*(.37f+rr*.16f),rr*1.06f+.52f));
        float4 grain=gasAt(field,float3(path*.52f+base.gr*.17f,4.7f*rr+base.b*.23f));
        float drift=rr+.048f*(base.x-.5f)+.012f*(grain.y-.5f);
        float ring=bell((drift-.30f)/.078f)+.48f*bell((drift-.418f)/.018f);
        float strand=pow(.5f+.5f*cos(213.f*drift-9.f*t),6.f)*.41f+.74f*sq(grain.b);
        float3 hue=mix(violet,blue,.5f+.5f*cos(a));
        col+=hue*ring*(.45f+.56f*cos(2.f*a-1.f)*cos(2.f*a-1.f))*(.25f+strand)*(.23f+1.18f*base.r);
    }
    // Sheets of radiating particles follow dipole curves, with changing
    // shell spacing, attenuation and limb scattering instead of hard outlines.
    if (r<.63f && r>core-.002f) {
        float phi=atan2(v,abs(u));
        float k=r/max(.003f,1.f-sq(v/r));
        if(k<.62f){
            float3 flux=float3(2.21f*k,phi*.204f+.155f*sign(u),.7f+.064f*sin(t));
            float4 flow=gasAt(field,flux+float3(.026f*turn(2.f*t),0));
            float4 bundle=gasAt(field,flux*float3(7.f,1.28f,3.f)+flow.yzx*.245f);
            float m=log(k)*24.f+flow.r*4.2f+bundle.y*.62f+.84f*cos(3.f*t);
            float stream=pow(.5f+.5f*cos(m),11.f)+.58f*pow(.5f+.5f*cos(m*1.71f+.37f),22.f);
            float packet=pow(.5f+.5f*cos(phi*6.f-12.f*t+sign(u)*m*.13f+flow.x),3.f);
            float scatter=bell((k-.184f)/.186f)*smoothstep(.108f,.141f,k);
            float3 hue=mix(blue,violet,smoothstep(-.22f,.21f,u));
            col+=hue*scatter*(.15f+.91f*packet)*(.22f+1.15f*bundle.b)*(stream+.14f*flow.b);
        }
    }
    // Fixed 3D plasma coordinates rotate with the stellar surface.
    if(r<core+.0015f) {
        float3 n=float3(q/core,sqrt(max(0.f,1.f-sq(r/core))));
        float2 rotated=rotate(n.xz,spin);
        float3 m=float3(rotated.x,n.y,rotated.y);
        float4 swirls=gasAt(field,m*.374f+.037f*turn(t).xyx);
        float3 adv=m*.64f+.28f*swirls.yxz;
        float4 fil=gasAt(field,adv);
        float4 cells=gasAt(field,adv*2.88f+.26f*fil.xyz);
        float4 micro=gasAt(field,m*6.99f+.40f*cells.rga);
        float lanes=bell((fil.g+.22f*cells.r+.08f*micro.g-.652f)/.065f);
        float temp=saturate(.48f*swirls.w+.34f*cells.b+.36f*fil.x+.21f*micro.z);
        float ash=smoothstep(.35f,.64f,swirls.r+.18f*(cells.g-.5f));
        float3 mantle=mix(float3(.082f,.29f,1.23f),float3(.499f,.086f,.93f),ash);
        float3 ball=mantle*(.34f+1.55f*temp+.53f*lanes);
        ball+=ice*(.74f*pow(temp,3.f)+.82f*lanes*sq(micro.b)+.21f*cells.w);
        float brightness=.57f+.50f*smoothstep(.36f,.74f,fil.r+.21f*(cells.g-.5f));
        float exposure=.77f+.22f*dot(n,normalize(float3(-.37f,-.80f,.36f)));
        ball*=brightness*exposure;
        ball+=ice*(.22f+.88f*brightness)*pow(micro.a,3.f)*sq(cells.r);
        float limb=pow(1.f-n.z,1.56f);
        ball+=ice*(1.8f*limb+pow(abs(dot(n,axis)),9.f)*3.95f);
        col=mix(col,ball,1.f-smoothstep(core-.00068f,core+.00068f,r));
    }
    float halo=abs(r-core);
    float2 dir=q/max(r,.001f);
    float4 rim=gasAt(field,float3(dir*1.24f+.032f*turn(2.f*t),halo*6.f+.147f));
    float4 spark=gasAt(field,float3(dir*3.9f+.28f*rim.gb,halo*13.f+.22f));
    float ray=.45f+.8f*rim.g+.73f*sq(spark.z);
    col+=(.78f+.30f*pulse)*(.47f*ice+.66f*pole)*ray*(.62f*bell(halo/.021f)+1.42f*bell(halo/.0031f));
    col+=ice*(1.3f+.9f*facing)*bell(u/.027f)*bell((f-core)/.021f);
    col+=pole*.15f*bell(disk.y/.0027f)*bell(disk.x/.411f);
    return col;
}
