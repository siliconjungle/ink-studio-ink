module StudioMusicMeters;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Stage {b0:f64,b1:f64,b2:f64,a1:f64,a2:f64,}
record Filters {shelf:Stage,high:Stage,hop:f64,}
record State {z1:f64,z2:f64,y:f64,}
record Channel {shelf:State,high:State,}
record History {channels:List<Channel>,frames:f64,energy:f64,whole:f64,}
record Chunk {history:History,hops:List<f64>,}

pub fn filters(rate:f64)->Filters {
    let pi=3.141592653589793f64;
    let q=0.7071752369554196f64;
    let k=math.tan(pi*1681.974450955533f64/rate);
    let vh=math.pow(10f64,3.999843853973347f64/20f64);
    let vb=math.pow(vh,0.4996667741545416f64);
    let a=1f64+k/q+k*k;
    let shelf=Stage{b0:(vh+vb*k/q+k*k)/a,b1:2f64*(k*k-vh)/a,b2:(vh-vb*k/q+k*k)/a,
        a1:2f64*(k*k-1f64)/a,a2:(1f64-k/q+k*k)/a};
    let kh=math.tan(pi*38.13547087602444f64/rate);
    let qq=0.5003270373238773f64;
    let ah=1f64+kh/qq+kh*kh;
    let high=Stage{b0:1f64,b1:-2f64,b2:1f64,a1:2f64*(kh*kh-1f64)/ah,a2:(1f64-kh/qq+kh*kh)/ah};
    return Filters{shelf:shelf,high:high,hop:math.max(1f64,number.round(rate/10f64))};
}
fn filter_sample(x:f64,c:Stage,z:State)->State {
    let y=x*c.b0+z.z1;
    return State{z1:x*c.b1+z.z2-c.a1*y,z2:x*c.b2-c.a2*y,y:y};
}
fn zero()->Channel {
    let z=State{z1:0f64,z2:0f64,y:0f64};
    return Channel{shelf:z,high:z};
}
pub fn initial(count:u32)->History {
    return History{channels:buffer_fill(count,zero()).freeze(),frames:0f64,energy:0f64,whole:0f64};
}
// Calls end at interleaved frame boundaries. Preserve both filter states and
// unfinished 100 ms windows across chunks without changing summation order.
record Scan {channels:Buffer<Channel>,frames:f64,energy:f64,whole:f64,hops:Buffer<f64>,ch:u32,}
fn advance(x:f64,coeff:Filters,n:u32,s:Scan)->Scan {
    let old=s.channels.at_or(s.ch,zero());
    let shelf=filter_sample(x,coeff.shelf,old.shelf);
    let high=filter_sample(shelf.y,coeff.high,old.high);
    let channels=s.channels.set(s.ch,Channel{shelf:shelf,high:high});
    let energy=s.energy+high.y*high.y;
    let complete=s.ch+1==n;
    let frames=if complete {s.frames+1f64} else {s.frames};
    if complete && frames==coeff.hop {
        return Scan{channels:channels,frames:0f64,energy:0f64,whole:s.whole+energy,hops:s.hops.push(energy/coeff.hop),ch:0};
    }
    return Scan{channels:channels,frames:frames,energy:energy,whole:s.whole,hops:s.hops,ch:if complete {0} else {s.ch+1}};
}
pub fn process(samples:List<f64>,coeff:Filters,h:History)->Chunk {
    let n=length(h.channels);
    var channels:Buffer<Channel>=Buffer.empty();
    for c in h.channels {channels=channels.push(c);}
    let start=Scan{channels:channels,frames:h.frames,energy:h.energy,whole:h.whole,hops:Buffer.empty(),ch:0};
    let s=repeat_until(length(samples),start,fn(old)=>false,fn(i)=>fn(old)=>advance(samples.at_or(i,0f64),coeff,n,old));
    return Chunk{history:History{channels:s.channels.freeze(),frames:s.frames,energy:s.energy,whole:s.whole},hops:s.hops.freeze()};
}
fn lufs(x:f64)->f64 {return -0.691f64+10f64*math.log10(x);}
pub fn loudness(hops:List<f64>,h:History,frames:f64)->f64 {
    var blocks:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in hops {
        if i>=3 {
            blocks=blocks.push((hops.at_or(i-3,0f64)+hops.at_or(i-2,0f64)+hops.at_or(i-1,0f64)+x)/4f64);
        }
        i=i+1;
    }
    if i<4 {blocks=blocks.push((h.whole+h.energy)/math.max(1f64,frames));}
    var absolute:Buffer<f64>=Buffer.empty();
    var sum:f64=0f64;
    for x in blocks.freeze() {
        if lufs(x)>=-70f64 {absolute=absolute.push(x);sum=sum+x;}
    }
    let values=absolute.freeze();
    if length(values)==0 {return f64_from_bits(18442240474082181120);}
    let relative=sum/f64_from_u32(length(values))/10f64;
    var count:f64=0f64;
    var gated:f64=0f64;
    for x in values {if x>=relative {gated=gated+x;count=count+1f64;}}
    return lufs(gated/count);
}

record Level {peak:f64,power:f64,}
pub fn level(samples:List<f64>,prior:Level)->Level {
    var peak:f64=prior.peak;
    var power:f64=prior.power;
    for x in samples {peak=math.max(peak,math.abs(x));power=power+x*x;}
    return Level{peak:peak,power:power};
}
pub fn rms(power:f64,count:f64)->f64 {return sqrt(power/math.max(1f64,count));}
fn sinc(x:f64)->f64 {
    let angle=3.141592653589793f64*x;
    return if math.abs(x)<1e-9f64 {1f64} else {math.sin(angle)/angle};
}
fn weight(phase:f64,i:u32)->f64 {
    let x=phase-(f64_from_u32(i)-7f64);
    return sinc(x)*sinc(x/8f64);
}
pub fn taps(phase:f64)->List<f64> {
    let start:Buffer<f64>=Buffer.empty();
    let weights=repeat_until(16,start,fn(old)=>false,fn(i)=>fn(old)=>old.push(weight(phase,i))).freeze();
    var total:f64=0f64;
    for x in weights {total=total+x;}
    let scale=total;
    return weights.map(fn(w)=>w/scale);
}
// Each output channel sample has 7 frames of lookbehind and 8 of lookahead.
// Zero padding is supplied by the host only at the ends of the recording.
fn estimate_at(samples:List<f64>,stride:u32,pos:u32,weights:List<List<f64>>,prior:f64)->f64 {
    let best=repeat_until(16,0f64,fn(old)=>false,fn(i)=>fn(old)=>math.max(old,math.abs(samples.at_or(pos+i*stride,0f64))));
    if best<prior*0.45f64 {return prior;}
    var estimate:f64=prior;
    for row in weights {
        var value:f64=0f64;
        var at:u32=pos;
        for w in row {value=value+samples.at_or(at,0f64)*w;at=at+stride;}
        estimate=math.max(estimate,math.abs(value));
    }
    return estimate;
}
pub fn true_peak(samples:List<f64>,stride:u32,count:u32,weights:List<List<f64>>,prior:f64)->f64 {
    return repeat_until(count,prior,fn(old)=>false,fn(i)=>fn(old)=>estimate_at(samples,stride,i,weights,old));
}
