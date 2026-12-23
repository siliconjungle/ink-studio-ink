module StudioLensHistory;
import "portlens_signals.ink" as s;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

pub fn tick(time:f64,origin:f64,fps:f64)->f64 {return floor((time-origin)*fps+1e-8f64);}
pub fn still(a:List<f64>,b:List<f64>)->Bool {
    var same:Bool=length(a)<=length(b);
    var i:u32=0;
    for x in a {
        same=same && m.abs(x-b.at_or(i,0f64))<1e-5f64;
        i=i+1;
    }
    return same;
}
pub fn retained(tick:f64,lag:f64)->List<f64> {
    let first=m.max(0f64,tick-lag);
    return buffer_fill(n.uint32(tick-first+1f64),0).freeze().map_indexed(fn(i)=>fn(x)=>first+f64_from_u32(i));
}
pub fn at(tick:f64,mode:String,start:f64,frames:f64)->f64 {
    if mode=="delay" {return tick-frames;}
    if mode=="hold" {return start;}
    let elapsed=tick-start-frames;
    return if elapsed>=0f64 {start+n.remainder(elapsed,frames)} else {-1f64};
}
record Clock {elapsed:f64,capture:Bool,sample:f64,decay:f64,}
pub fn clock(time:f64,prior:Bool,last:f64,delta:f64,halfLife:f64)->Clock {
    let elapsed=if prior {time-last} else {0f64};
    return Clock {elapsed:elapsed,capture:!prior || last<time,sample:if n.truthy(elapsed) {elapsed} else {delta},
        decay:if prior {m.pow(2f64,-elapsed/halfLife)} else {0f64}};
}
pub fn due(tick:f64,prior:f64,phase:f64,every:f64)->Bool {
    return tick>prior && s.mod(tick-phase,every)<tick-prior;
}
pub fn grid(tick:f64,prior:f64,every:f64)->List<f64> {
    return [s.mod(tick,every),m.min(tick-prior,every)];
}
fn bounded(x:f64,high:f64)->f64 {return m.max(0f64,m.min(x,high));}
pub fn rect(x:f64,y:f64,width:f64,height:f64,w:f64,h:f64)->List<f64> {
    return [bounded(x,w),bounded(y,h),bounded(x+width,w),bounded(y+height,h)];
}
pub fn alpha(data:List<f64>,low:f64,high:f64,exact:Bool,wanted:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for value in data {
        out=out.push(0f64);
        out=out.push(0f64);
        out=out.push(0f64);
        out=out.push(if exact {if value==wanted {255f64} else {0f64}} else {n.round(r.sat((value-low)/(high-low))*255f64)});
    }
    return out.freeze();
}
pub fn straight(rgba:List<f64>)->List<f64> {
    let alpha=rgba.at_or(3,0f64);
    return [m.min(255f64,n.round(rgba.at_or(0,0f64)*255f64/alpha)),
        m.min(255f64,n.round(rgba.at_or(1,0f64)*255f64/alpha)),m.min(255f64,n.round(rgba.at_or(2,0f64)*255f64/alpha))];
}
pub fn coord(a:f64,pixels:f64,size:f64)->f64 {return floor((a+0.5f64)*pixels/size);}
pub fn particle(found:Bool,alpha:Bool,value:f64,gate:f64)->String {
    if !found {return "no-particle";}
    if alpha {return "applied";}
    return if n.truthy(n.round(value*gate)) {"particle-occluded"} else {"masked-out"};
}
pub fn reason(receiver:Bool,selected:Bool,status:f64,chosen:Bool,active:Bool,alpha:Bool)->String {
    if !receiver {return "no-visible-receiver";}
    if !selected {return "receiver-mismatch";}
    if status==0f64 {return "no-receiver-depth";}
    if status==1f64 {return "outside-projection-reach";}
    if status==2f64 {return "outside-chart";}
    if !chosen {return if active {"below-threshold"} else {"no-active-stamp"};}
    return if alpha {"applied"} else {"masked-out"};
}
record Sample {present:Bool,value:f64,threshold:f64,}
record Match {index:u32,active:Bool,}
pub fn chooseSample(samples:List<Sample>)->Match {
    var index:u32=0;
    var active:Bool=false;
    var i:u32=0;
    for sample in samples {
        i=i+1;
        if sample.present && sample.value>=sample.threshold {index=i;}
        if sample.present && sample.value>0f64 {active=true;}
    }
    return Match {index:index,active:active};
}
