const {execFileSync}=require("node:child_process");
const file=process.argv[2]
const probe=JSON.parse(execFileSync("ffprobe",["-v","error","-show_streams","-of","json",file])).streams
const tr=probe[0];
console.log(tr.codec_name,tr.profile,tr.pix_fmt,tr.width,tr.height,tr.nb_frames,tr.duration,tr.avg_frame_rate,tr.color_primaries,tr.color_transfer)
const { basename } = require("node:path");
const name = basename(file, ".mov");
const stock = ["SonomaLight","SonomaDark"].includes(name);
const dunes = name.startsWith("Mojave");
const wide = stock || dunes || name === "MontereyMidnight";
const seconds = name === "Orbit" ? 1200 : stock || name.startsWith("Monterey") || name.startsWith("Mojave") || ["Pulsar","Wormhole","Nebula","Infinity","Tesseract","BlackHole","Ember"].includes(name) ? 90 : 120;
const frames = 30 * seconds;
if((dunes || name === "MontereyMidnight" || ["Pulsar","Wormhole","Nebula","Infinity","Orbit","BlackHole","Tesseract"].includes(name)) && (tr.profile!=="Main 10" || tr.pix_fmt!=="yuv420p10le" || tr.color_primaries!=="smpte432"))
  throw Error("Check precision and gamut for "+name);
if(probe.length!==1 || tr.codec_name!=="hevc" || tr.avg_frame_rate!=="30/1" || tr.nb_frames!=frames ||
   tr.width!==(wide ? 3840 : 3024) || tr.height!==(wide ? 2160 : 1964) ||
   Math.abs(Number(tr.duration)-seconds)>0.001)throw Error("Check track");
function read(index,n){return execFileSync("ffmpeg",["-loglevel","error","-ss",(index/30).toFixed(6),"-i",file,"-vf","scale=756:"+(wide?426:491)+":in_color_matrix=bt709,format=rgb24","-frames:v",String(n),"-f","rawvideo","-"],{maxBuffer:16*1024*1024})}
const pixels=756*(wide?426:491)*3;
const points=Buffer.concat([read(frames-3,3),read(0,3)]);
if(points.length!==pixels*6) throw Error('Check frame count: '+points.length)
for(let k=1;k<6;k++){
let sum=0,sq=0,m=0;
for(let i=0;i<pixels;i++){let d=Math.abs(points[k*pixels+i]-points[(k-1)*pixels+i]);sum+=d;sq+=d*d;m=Math.max(d,m)}
console.log(k===3?"loop seam":"consecutive frames", "mean difference on 8-bit channels", (sum/pixels).toFixed(4),"RMSE",(sq/pixels)**.5,"max",m)
}

// Optional validation on samples throughout the timeline in addition to the seam.
if (process.argv.includes("--palette")) {
  const width=258, height=wide?146:168;
  const warm = name === "MojaveDay" || name === "MojaveSunset";
  let sand = 0;
  let total=0, other=0, min=360, max=0;
  for (let k=0; k<9; k++) {
    const time=seconds*k/9;
    const frame=execFileSync("ffmpeg",["-v","error","-ss",time.toFixed(3),"-i",file,
      "-vf","scale="+width+":"+height+":in_color_matrix=bt709,format=rgb24","-frames:v","1","-f","rawvideo","-"]);
    if (frame.length !== width*height*3) throw Error("Frame missing at "+time);
    for(let i=0; i<frame.length; i+=3) {
      const r=frame[i], g=frame[i+1], b=frame[i+2];
      const span = Math.max(r,g,b)-Math.min(r,g,b);
      if(span < 14) continue; // Near-black or neutral pixels have unstable hue.
      total++;
      if (warm && r > b + 20 && r > g && g > b) sand++;
      if(b<Math.max(r,g)) { other++; continue; }
      const hue=240+60*(r-g)/span;
      min=Math.min(min,hue);
      max=Math.max(max,hue);
      if (hue<205 || hue>289) other++;
    }
  }
  if (warm) {
    console.log(name,"warm sand and horizon samples",sand,"of",total);
    if (sand < width * height * 9 * .04) throw Error("Insufficient warm tones");
  } else {
    console.log(name,"hue", min.toFixed(1),max.toFixed(1),"outside blue/violet",other,"of",total);
    if (!total || other/total > 0.0001) throw Error("Unexpected colors");
  }
}
