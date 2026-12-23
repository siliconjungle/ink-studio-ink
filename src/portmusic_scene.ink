module StudioMusicScene;
import "portmusic_resample.ink" as r;
import "js_math.ink" as m;

record Placement {first:f64,last:f64,origin:f64,step:f64,start:f64,size:f64,looped:Bool,gain:f64,work:f64,}
record Voice {first:f64,end:f64,offset:f64,rate:f64,gain:f64,looped:Bool,}
pub fn placement(v:Voice,hz:f64,channels:f64,length:f64,rate:f64,start:f64,end:f64,gain:f64)->Placement {
    let size=length/channels;
    let step=r.step(v.rate,hz,rate);
    let offset=r.origin(v.offset,hz);
    let duration=m.max(0f64,0f64-floor((offset-size)/step));
    let stop=if v.end>=0f64 {v.end} else {if v.looped {9007199254740991f64} else {v.first+duration}};
    let first=m.max(start,v.first);
    let last=m.min(stop,end);
    return Placement{first:first,last:last,origin:offset,step:step,start:v.first,size:size,looped:v.looped,
        gain:v.gain*gain,work:m.max(0f64,last-first)*m.max(2f64,channels)};
}
pub fn selected(first:f64,last:f64,start:f64,end:f64,stem:String,choice:String)->Bool {
    return first<end && (last<0f64 || last>start) && (choice=="mix" || stem==choice);
}
pub fn frames(start:f64,end:f64)->f64 {
    let n=end-start;
    return if n>=1f64 && n<=16000000f64 && n==floor(n) {n} else {0f64};
}
record Sample {a:f64,b:f64,fraction:f64,}
fn address(i:f64,p:Placement,channels:f64)->f64 {
    let at=if p.looped {r.address(i,true,p.size)} else {i};
    return if at<0f64 || at>=p.size {-1f64} else {at*channels};
}
fn pair(p:Placement,t:f64,channels:f64)->Sample {
    let x=p.origin+(t-p.start)*p.step;
    let i=floor(x);
    return Sample{a:address(i,p,channels),b:address(i+1f64,p,channels),fraction:x-i};
}
pub fn positions(p:Placement,at:f64,size:u32,channels:f64)->List<Sample> {
    return buffer_fill(size,0f64).freeze().map_indexed(fn(i)=>fn(x)=>pair(p,at+f64_from_u32(i),channels));
}
record Stereo {left:f64,right:f64,}
fn downmix(data:List<f64>,base:u32,channels:u32,indices:List<u32>)->Stereo {
    if channels==1 {
        let mono=data.at_or(base,0f64);
        return Stereo{left:mono,right:mono};
    }
    var left:f64=0f64;
    var right:f64=0f64;
    for i in indices {
        let v=data.at_or(base+i,0f64);
        if (i & 1)==0 {left=left+v;} else {right=right+v;}
    }
    return Stereo{left:left/f64_from_u32(wrapping_shr(channels+1,1)),right:right/f64_from_u32(wrapping_shr(channels,1))};
}
pub fn mix(bus:List<f64>,data:List<f64>,points:List<Sample>,channels:u32,gain:f64)->List<f64> {
    let ids=buffer_fill(channels,0f64).freeze().map_indexed(fn(i)=>fn(x)=>i);
    var out:Buffer<f64>=Buffer.empty();
    var j:u32=0;
    for p in points {
        let a=downmix(data,j*channels,channels,ids);
        let b=downmix(data,(j+1)*channels,channels,ids);
        out=out.push(bus.at_or(j,0f64)+r.blend(a.left,b.left,p.fraction)*gain);
        out=out.push(bus.at_or(j+1,0f64)+r.blend(a.right,b.right,p.fraction)*gain);
        j=j+2;
    }
    return out.freeze();
}
record Sum {values:List<f64>,peak:f64,}
pub fn add(total:List<f64>,bus:List<f64>,prior:f64)->Sum {
    var peak:f64=prior;
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in bus {
        let a=if x<0f64 {-x} else {x};
        if a>peak {peak=a;}
        out=out.push(total.at_or(i,0f64)+x);
        i=i+1;
    }
    return Sum{values:out.freeze(),peak:peak};
}
pub fn peak(data:List<f64>,prior:f64)->f64 {
    var p:f64=prior;
    for x in data {
        let a=if x<0f64 {-x} else {x};
        if a>p {p=a;}
    }
    return p;
}
pub fn headroom(peaks:List<f64>)->f64 {
    return 1f64/foldl(peaks,1f64,fn(x)=>fn(y)=>m.max(x,y));
}
pub fn scale(data:List<f64>,gain:f64)->List<f64> {return data.map(fn(x)=>x*gain);}
