#define RIBBON 1
struct StripVertex {
    float4 position [[position]];
    float3 normal [[sample_perspective]];
    float3 point;
    float3 along;
    float2 uv [[sample_perspective]];
};
// Round the transverse profile of the Möbius strip. After a complete
// circuit the cross section is reversed, including the glass thickness.
static float3 ribbonPoint(float s,float a,float t){
    float2 r=turn(s);
    float3 center=float3(.389f*r.x,.180f*sin(2.f*s),.205f*r.y);
    float3 tangent=normalize(float3(-.389f*r.y,.360f*cos(2.f*s),.205f*r.x));
    float3 across=normalize(float3(-tangent.y,tangent.x,0));
    float3 binormal=cross(tangent,across);
    float twist=s*.5f+.19f+1.5f*t+.34f*sin(2.f*s-2.f*t)+.13f*cos(3.f*s+t);
    float2 q=turn(twist);
    float3 side=across*q.x+binormal*q.y;
    float3 up=cross(tangent,side);
    float2 oval=turn(a);
    float width=.077f+.0045f*sin(2.f*s-t)-.019f*pow(sq(sin(2.f*s)),3.f);
    float3 p=center+side*oval.x*width+up*oval.y*(1.f+.25f*sq(oval.x))*.0108f;
    p.yz=rotate(p.yz,.14f*sin(t));
    p.xy=rotate(p.xy,.105f*sin(t+.2f));
    return p;
}
vertex StripVertex ribbonVertex(uint id [[vertex_id]],constant float2 &params [[buffer(0)]]) {
    const uint ix[]={0,1,1,0,1,0};
    const uint iy[]={0,0,1,0,1,1};
    uint cell=id/6,n=id%6;
    float s=tau*float(cell/64+ix[n])/768.f,a=tau*float(cell%64+iy[n])/64.f;
    float t=params.x*tau;
    float3 p=ribbonPoint(s,a,t);
    float3 along=ribbonPoint(s+.0015f,a,t)-ribbonPoint(s-.0015f,a,t);
    float3 across=ribbonPoint(s,a+.009f,t)-ribbonPoint(s,a-.009f,t);
    StripVertex out;
    out.position=float4(p.x*2.f/params.y,-p.y*2.f,.5f-p.z,1.f);
    out.normal=normalize(cross(along,across));
    out.point=p;
    out.along=normalize(along);
    out.uv=float2(s,a);
    return out;
}
// Elongated area lights reflected by the glass. Keeping them fixed while
// the object turns makes the reflections slide across the curved edges.
static float3 studio(float3 r,float3 p,float t) {
    float a=dot(r,normalize(float3(.54f,-.82f,.29f)))+.22f*p.x-.07f*cos(t);
    float b=dot(r,normalize(float3(.27f,.82f,.63f)))+.18f*p.y;
    float c=dot(r,normalize(float3(-.83f,.095f,.56f)))+.23f*p.z;
    float3 warm=float3(.52f,.172f,1.f);
    float3 cool=float3(.10f,.38f,1.f);
    float3 key=float3(1.9f,2.18f,2.66f);
    float3 top=key*(.19f*bell(a/.23f)+.84f*bell((a-.13f)/.054f)+1.08f*bell((a-.171f)/.017f));
    float3 strip=(warm*1.6f+.19f*ice)*(bell((b+.32f)/.108f)+.83f*bell((b+.46f)/.024f));
    float3 left=cool*(1.39f*bell((c-.36f)/.24f)+2.56f*bell((c-.17f)/.042f));
    float3 bottom=warm*.91f*bell((a+.72f)/.16f)+cool*.72f*bell((b-.74f)/.11f);
    // A narrow cool softbox yields a crisp secondary edge in reflection.
    float box=dot(r,normalize(float3(-.36f,.40f,.74f)))+.19f*p.y;
    float silver=bell((box-.305f)/.022f)+.31f*bell((box-.392f)/.018f);
    return top+strip+left+bottom+ice*silver*1.89f;
}
static float3 glass(StripVertex v,float t){
    float s=v.uv.x;
    float3 p=v.point;
    float3 n=normalize(v.normal);
    float3 incoming=normalize(float3(p.xy*.18f,-1));
    if(dot(n,incoming)>0) n=-n;
    float cosI=saturate(-dot(n,incoming));
    float3 R=reflect(incoming,n);
    float3 T=refract(incoming,n,1.f/1.495f);
    float fresnel=.039f+.961f*pow(1.f-cosI,5.f);
    float side=abs(cos(v.uv.y));
    float d=1.f-side;
    float3 tangent=normalize(v.along);
    float3 across=normalize(cross(n,tangent));
    float3 internal=reflect(T,normalize(n+dot(T,across)*across*1.24f));
    float temperature=smoothstep(-.43f,.43f,p.x+.11f*sin(s-t)+.069f*R.y);
    float3 tint=mix(float3(.04f,.181f,.94f),float3(.50f,.058f,.94f),temperature);
    float3 refraction=studio(internal,p,t);
    float3 reflection=studio(R,p,t);
    float3 outside=studio(T,p,t);
    float front=smoothstep(-.18f,.18f,p.z);
    float glint=.50f+.5f*cos(3.f*s-4.f*t+side*2.6f);
    float3 body=tint*(.104f+.14f*glint+.33f*sq(side)+fresnel*.57f);
    body+=reflection*(.26f+fresnel*.63f+.33f*sq(side));
    body+=refraction*(.13f+.50f*sq(side))*(tint+.36f);
    body+=outside*(.14f+.54f*sq(side))*(tint+.16f);
    float film=bell((d-.041f)/.019f)+.29f*bell((d-.128f)/.043f);
    float filament=bell(d/.009f)+.82f*bell((d-.025f)/.008f);
    float caustic=pow(.5f+.5f*cos(5.8f*dot(n,normalize(float3(-.24f,.74f,.5f)))+s*3.f-t*2.f),7.f);
    body+=(tint+.11f*ice)*film*(.35f+1.28f*caustic);
    body+=(.81f*tint+.55f*ice)*filament*(.35f+1.15f*glint);
    body+=ice*(1.42f*pow(fresnel,2.f)+.43f*caustic*sq(side));
    // Integrate very thin edge reflections to limit subpixel glints.
    float edgeCoverage=smoothstep(.945f,1.f,side);
    body=mix(body,.7f*tint+(.39f+glint*.71f)*ice,fresnel*.52f*edgeCoverage);
    body+=ice*2.4f*pow(caustic,4.f)*bell((d-.08f)/.028f);
    // Occlusion on the back of the loop follows the tilted crossing.
    float shadow=bell((p.y+.87f*p.x)/.087f)*bell(p.x/.19f);
    return body*mix(.67f,1.09f,front)*(1.f-.73f*(1.f-front)*shadow);
}
fragment float4 ribbonBackground(StripVertex v [[stage_in]],constant float2 &params [[buffer(0)]]) {
    return float4(glass(v,params.x*tau),1.f);
}
fragment float4 ribbonFragment(StripVertex v [[stage_in]],constant float2 &params [[buffer(0)]],
                               texture2d<float> background [[texture(0)]]) {
    float3 body=glass(v,params.x*tau);
    if(v.point.z>.07f && abs(v.point.x)<.26f){
        float3 n=normalize(v.normal);
        n=n.z<0.f ? -n:n;
        float3 transmitted=refract(float3(0,0,-1),n,1.f/1.49f);
        float2 uv=v.position.xy/float2(background.get_width(),background.get_height());
        float2 refracted=transmitted.xy*float2(1.f/params.y,1.f)*.097f;
        float3 back=background.sample(skys,uv+refracted,level(0.f)).rgb;
        float amount=.58f*smoothstep(.06f,.6f,n.z)*bell(v.point.x/.155f);
        body+=back*amount*float3(.76f,.82f,1.f);
    }
    return float4(body,1.f);
}
static float3 scene(float2 p,float t,float4 surface){
    float2 q=rotate(p,-.105f*sin(t+.2f));
    float u=clamp(q.x/.389f,-1.f,1.f);
    float y=sqrt(1.f-u*u)*(.360f*u+.028f*sin(t));
    float dist=length(float2(max(0.f,abs(q.x)-.389f),min(abs(q.y+y),abs(q.y-y))));
    float3 hue=mix(blue,violet,smoothstep(-.35f,.35f,q.x));
    float3 col=float3(.006f,.005f,.024f)+stars(p,t)*.34f;
    col+=hue*(.096f*exp(-sq(p.x/.58f)-sq(p.y/.32f))+.12f*bell(dist/.114f));
    return col*(1.f-surface.w)+surface.rgb;
}
