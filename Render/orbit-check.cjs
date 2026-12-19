// Cross-check the encoded movie against ground locations. Project independent
// landmarks into the view, then look for the corresponding satellite lights.
const {execFileSync} = require("node:child_process");
const file = process.argv[2];
const probe = JSON.parse(execFileSync("ffprobe", ["-v","error","-select_streams","v:0",
    "-show_entries","stream=width,height,duration,nb_frames,avg_frame_rate","-of","json",file])).streams[0];
const duration = Number(probe.duration);
if (![30,1200].includes(duration) || Number(probe.nb_frames)!==30*duration || probe.avg_frame_rate!=="30/1")
    throw Error("Expected a 20-minute orbit or a 30-second preview");
const {sin,cos,acos,asin,atan2,PI} = Math;
const deg=PI/180, incline=7*deg, node=-110*deg, yaw=-28*deg, roll=21.6*deg;
const radius=1.61, pitch=acos(1/radius)+.055, focal=1.58;
const width=1512, height=982;
function project(lat,lon,fraction) {
    const u=(360*fraction-73)*deg-node;
    const phi=asin(sin(u)*sin(incline));
    const lambda=node+atan2(sin(u)*cos(incline),cos(u));
    const p=lat*deg, d=lon*deg-lambda;
    const z=sin(p)*sin(phi)+cos(p)*cos(phi)*cos(d);
    if(z<1/radius) return null;
    const east=cos(p)*sin(d), north=sin(p)*cos(phi)-cos(p)*sin(phi)*cos(d);
    const axis=cos(yaw)*north+sin(yaw)*east;
    const depth=cos(pitch)*axis-sin(pitch)*(z-radius);
    if(depth<=0) return null;
    const a=focal*(cos(yaw)*east-sin(yaw)*north)/depth;
    const b=focal*(sin(pitch)*axis+cos(pitch)*(z-radius))/depth;
    const x=width*(.5+cos(roll)*a-sin(roll)*b);
    const y=height/2-width*(sin(roll)*a+cos(roll)*b);
    if(x<8||x>=width-8||y<8||y>=height-8) return null;
    return [Math.round(x-.5), Math.round(y-.5)];
}
const sites=[
    ["Miami",25.76,-80.19,0], ["Tampa",27.95,-82.46,0],
    ["Lisbon",38.72,-9.14,275], ["Cairo",30.04,31.24,400],
    ["Dubai",25.20,55.27,480], ["Mumbai",19.08,72.88,530],
    ["Taipei",25.03,121.56,700], ["Tokyo",35.68,139.69,760],
    ["Los Angeles",34.05,-118.24,1100], ["Mexico City",19.43,-99.13,1160]
];
let frames = new Map();
for(const [name,lat,lon,second] of sites) {
    const index=Math.round(second*duration/1200*30);
    const pixel=project(lat,lon,index/(30*duration));
    if(!pixel) throw Error(name+" outside the camera frustum");
    if(!frames.has(index)) {
        const opts = ["-v","error","-ss",(index/30).toFixed(6),"-i",file,"-vf",
            "scale=1512:982:in_color_matrix=bt709,format=gray","-frames:v","1","-f","rawvideo","-"];
        const buf=execFileSync("ffmpeg",opts,{maxBuffer:width*height*2});
        if(buf.length!==width*height) throw Error("Incomplete frame at "+index);
        frames.set(index,buf);
    }
    let peak=0;
    const [x,y]=pixel, frame=frames.get(index);
    for(let j=-4;j<=4;j++) for(let i=-4;i<=4;i++) peak=Math.max(peak,frame[(y+j)*width+x+i]);
    const ok=peak>=116;
    console.log(ok?"PASS":"FAIL",name,"at",second,"seconds, expected pixel",pixel,"peak luma",peak);
    if(!ok) process.exitCode=1;
}
