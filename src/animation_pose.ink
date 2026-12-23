module StudioAnimationPose;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_deform.ink" as deform;
import "js_number.ink" as number;

pub fn add(old:List<f64>,values:List<f64>,multiply:Bool,weight:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in values {
        let previous=old.at_or(i,0f64);
        let scale=r.max(0.01f64,1f64+(x-1f64)*weight);
        out=out.push(if multiply {previous*scale} else {previous+x*weight});
        i=i+1;
    }
    return out.freeze();
}
pub fn influence(start:f64,stop:f64,duration:f64,blend:f64,time:f64,weight:f64)->f64 {
    if time<start||time>stop {return 0f64;}
    let left=if start>0f64&&blend!=0f64 {r.smooth((time-start)/blend)} else {1f64};
    let right=if stop<duration&&blend!=0f64 {r.smooth((stop-time)/blend)} else {1f64};
    return r.sat(weight)*r.min(left,right);
}
pub fn driver(value:f64,absolute:Bool,from:f64,to:f64,linear:Bool)->f64 {
    let v=if absolute {m.abs(value)} else {value};
    let t=(v-from)/(to-from);
    if is_nan(t) {return t;}
    return if linear {r.sat(t)} else {r.smooth(t)};
}
pub fn layer_time(time:f64,start:f64,speed:f64,offset:f64,dur:f64,loop:Bool)->f64 {
    let t=r.max(0f64,time-start)*speed+offset;
    return if loop {number.remainder(t,dur)} else {r.min(dur,t)};
}
record Channel {use:Bool,value:f64,multiplier:f64,offset:f64,lo:f64,hi:f64,}
pub fn copy(old:List<f64>,channels:List<Channel>,owner:Bool,multiply:Bool,weight:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in old {
        let c=channels.at_or(i,Channel{use:false,value:0f64,multiplier:1f64,offset:0f64,lo:x,hi:x});
        let v=c.value*c.multiplier;
        let own=if multiply {v*x} else {v+x};
        let target=if c.use {(if owner {own} else {v})+c.offset} else {x};
        out=out.push(r.mix(x,r.min(c.hi,r.max(c.lo,target)),weight));
        i=i+1;
    }
    return out.freeze();
}
pub fn follow(rot:List<f64>,now:List<f64>,old:List<f64>,limit:f64,weight:f64,strength:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in rot {
        let diff=deform.short_angle(now.at_or(i,0f64),old.at_or(i,0f64));
        out=out.push(x+m.clamp(diff,-limit,limit)*weight*strength);
        i=i+1;
    }
    return out.freeze();
}
pub fn control(position:f64,reverse:Bool,duration:f64)->f64 {
    let h=m.clamp(position,-1f64,1f64)*(if reverse {-1f64} else {1f64});
    return (h+1f64)/2f64*duration;
}
pub fn passed(t:f64,start:f64,stop:f64,loop:Bool)->Bool {
    return if loop&&stop<start {t>start||t<=stop} else {t>start&&t<=stop};
}

// The order of the selected layers is meaningful. A driver always reads
// the state at the start of a pass, independent of preceding corrections.
record Layer {solo:Bool,enabled:Bool,corrective:Bool,driver:Bool,}
record Pass {capture:Bool,order:List<u32>,}
pub fn pass(layers:List<Layer>,phase:String)->Pass {
    var solo:Bool=false;
    var capture:Bool=false;
    for layer in layers {
        solo=solo||(layer.solo&&layer.enabled);
        capture=capture||layer.driver;
    }
    var order:Buffer<u32>=Buffer.empty();
    var index:u32=0;
    for layer in layers {
        let matches=if layer.corrective {phase!="base"} else {phase!="corrective"};
        if matches&&layer.enabled&&(!solo||layer.solo) {order=order.push(index);}
        index=index+1;
    }
    return Pass{capture:capture&&phase!="base",order:order.freeze()};
}
pub fn solo(keys:List<f64>,time:f64)->u32 {
    var i:u32=0;
    var past:Bool=false;
    for t in keys {
        past=past||t>time;
        if !past {i=i+1;}
    }
    return i;
}
pub fn visibility(parts:List<String>,selected:String)->List<f64> {
    return parts.map(fn(part)=>if part==selected {1f64} else {0f64});
}
pub fn ghost_keys(keys:List<f64>,time:f64)->List<f64> {
    var lo:f64=0f64;
    var hi:f64=0f64;
    var left:Bool=false;
    var right:Bool=false;
    for key in keys {
        if key<time-1e-5f64&&(!left||key>lo) {lo=key;left=true;}
        if key>time+1e-5f64&&(!right||key<hi) {hi=key;right=true;}
    }
    if left&&right {return [lo,hi];}
    if left {return [lo];}
    if right {return [hi];}
    return [];
}
pub fn ghost_spacing(time:f64,duration:f64,spacing:f64)->List<f64> {
    let lo=r.max(0f64,time-spacing);
    let hi=r.min(duration,time+spacing);
    let left=m.abs(lo-time)>1e-5f64;
    let right=m.abs(hi-time)>1e-5f64;
    if left&&right {return [lo,hi];}
    if left {return [lo];}
    if right {return [hi];}
    return [];
}
pub fn event_indices(times:List<f64>,t0:f64,t1:f64,loop:Bool)->List<u32> {
    var indices:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for t in times {
        if passed(t,t0,t1,loop) {indices=indices.push(i);}
        i=i+1;
    }
    return indices.freeze();
}
