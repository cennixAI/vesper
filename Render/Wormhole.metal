// Two light paths meet at an inclined throat. Each samples a different
// direction in the HDR sky. The derivative of the radial map chooses a
// softer mip at the critical curve to prevent subpixel stars sparkling.
static float3 scene(float2 p,float t,texture2d<float> sky,texture3d<float> field){
    float2 q=rotate(p,.31f);
    q.y*=1.065f;
    float r=max(length(q),.00001f);
    float2 d=q/r;
    float a=atan2(q.y,q.x);
    float radius=.252f+.0053f*cos(t);
    float x=r/radius;
    float delta=x-1.f;
    float sep=abs(delta);
    float z=sign(delta)*log(1.f+sep*4.7f);
    float3 col=float3(.004f,.004f,.016f);
    float lens=1.f/(sep+.016f);
    float look=.09f*sin(t);
    if(x<1.f){
        float f=sqrt(max(.000001f,1.f-x*x));
        float yaw=1.31f-.18f*cos(t)+.65f*log(.058f+f);
        float2 remote=rotate(q*(1.68f/(.87f+f)),yaw)+float2(.043f,.044f)+.032f*turn(t);
        float3 behind=skyAt(sky,remote,.38f+.83f*log2(1.f+.071f*lens));
        // Magnification and a second, attenuated path wrap the same
        // remote star field around the inside of the portal.
        float arc=smoothstep(.43f,1.f,x);
        col+=behind*float3(.80f,.91f,1.05f)*(.84f-.28f*arc);
        float2 echo=rotate(d,-.33f+look+.91f*z)*(.116f+.40f*sep)+float2(.04f,.074f);
        col+=skyAt(sky,echo,.86f)*arc*.57f;
        col+=float3(.02f,.09f,.31f)*pow(x,3.f);
    }else{
        float im=radius*sqrt(x*x-1.f);
        float2 uv=rotate(d,-.6f/sq(x)+look+.42f*log(1.01f-1.f/x))*.69f*im;
        uv+=float2(.017f,-.06f)+.016f*turn(t);
        col+=skyAt(sky,uv,.16f+.79f*log2(1.f+.037f*lens))*.67f;
        col+=stars(rotate(q,.024f*sin(t))*(.92f-.30f/sq(x)),t)*.67f;
    }
    float3 colorA=float3(.39f,.092f,1.f),colorB=float3(.087f,.29f,1.f);
    float b=a-1.07f*z-2.f*t;
    float2 path=turn(b);
    float4 base=gasAt(field,float3(path*.23f,.14f*z+.34f));
    float4 dust=gasAt(field,float3(path*.59f,.94f*z)+.18f*base.rgb);
    float4 fine=gasAt(field,float3(path*1.74f,4.24f*z)+.27f*dust.agr);
    float offset=.086f*(base.y-.50f)+.034f*(dust.y-.50f)+.009f*(fine.x-.50f);
    float lane=z+offset;
    float3 paint=mix(colorA,colorB,.50f+.50f*cos(2.f*a+.76f-2.08f*z+base.r*.93f));
    float swirl=(.14f+.86f*sq(base.z))*(.33f+1.53f*sq(dust.b));
    float strands=pow(.5f+.5f*cos(59.f*lane+base.r*1.6f+fine.r),5.f);
    float detail=pow(.5f+.5f*cos(176.f*lane+dust.a*2.5f),4.f);
    float fall=exp(-2.51f*sep)*smoothstep(.08f,.55f,x);
    col+=paint*fall*(.30f+.94f*swirl+strands*.56f+.22f*detail)*(.18f+.73f*dust.r+.68f*fine.g);
    // Material in several shells winds inward. Each shell is periodic in
    // azimuth and time. Cut off distant light below the opposite sky.
    for(int i=0;i<2;i++){
        float seed=float(i);
        float2 pol=float2((a+M_PI_F)/tau*238.f+33.f*z+seed*63.f+7.f*sin(t+seed),z*10.f+t*(6.f+seed)/tau+seed*7.f);
        float2 grid=floor(pol);
        grid.x-=238.f*floor(grid.x/238.f);
        grid.y-=(6.f+seed)*floor(grid.y/(6.f+seed));
        float chance=hash(grid);
        float2 h=fract(pol)-.5f;
        h.x+=.34f*(hash(grid+14.3f)-.5f);
        float spark=smoothstep(.76f,1.f,chance)*(.68f+.3f*cos(t*4.f+chance*425.f));
        float trail=bell(h.x*16.f)*bell(h.y*4.35f);
        float core=bell(h.x*10.f)*bell(h.y*12.f);
        col+=spark*(paint*trail+ice*core*1.36f)*smoothstep(.64f,.96f,x)*exp(-.79f*sep);
    }
    // Narrow caustics remain sharp against a softer, asymmetric halo.
    float lamp=a-2.f*t+.55f;
    float light=pow(.5f+.5f*cos(lamp),32.f)+.63f*pow(.5f+.5f*cos(lamp+3.2f),21.f);
    float arc=.51f+.47f*cos(3.f*b+1.9f*base.y+.8f*sin(a*5.f+3.f*t));
    float bright=(.52f+.81f*base.g+.74f*dust.r)*(.53f+arc*.57f+1.23f*light);
    float sharp=bell(delta/.0068f)+.42f*bell((delta-.018f-.004f*base.r)/.0038f);
    float soft=.76f*bell((delta+.005f)/.034f)+.62f*bell((delta+.029f)/.108f);
    col+=mix(paint,ice,.33f+.41f*light)*bright*(1.78f*sharp+soft);
    float2 flare=rotate(q,-2.f*t+.55f)-float2(radius,0.f);
    col+=ice*(1.32f*bell(length(flare)/.014f)+.31f*bell(length(flare)/.060f));
    col+=paint*(.17f+.68f*arc)*bell((delta-.106f+offset*.22f)/.0049f);
    return col;
}
