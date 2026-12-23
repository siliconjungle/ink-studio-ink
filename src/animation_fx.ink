module StudioAnimationFX;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "animation_timing.ink" as timing;
import "animation_raised.ink" as raised;

record Key {at:f64,amount:f64,ease:String,}
record Layer {
    keys:List<Key>,enabled:Bool,intensity:f64,lookback:f64,threshold:f64,
    copies:u32,opacity:f64,width:f64,samples:u32,
}
record Ghost {at:f64,opacity:f64,}
record Read {start:f64,span:f64,minimum:f64,width:f64,amount:f64,trail:List<Ghost>,sweep:List<f64>,}
record Box {lo:r.Point,hi:r.Point,}
record Shape {center:r.Point,size:r.Point,base:r.Point,tip:r.Point,indices:List<u32>,}
record Section {base:r.Point,tip:r.Point,}
record Parameters {axis:r.Point,explicit:Bool,strength:f64,limit:f64,gain:f64,threshold:f64,stretch:Bool,}
record Warp {enabled:Bool,axis:r.Point,stretch:f64,smear:f64,extent:f64,front:r.Point,}

pub fn range(v:f64,lo:f64,hi:f64)->Bool {return raised.fx_range(v,lo,hi);}
fn evaluate(keys:List<Key>,time:f64)->f64 {
    let a=keys.at_or(0,Key{at:0f64,amount:0f64,ease:""});
    let b=keys.at_or(length(keys)-1,a);
    if time<a.at||time>b.at {return 0f64;}
    if time==a.at {return a.amount;}
    if time==b.at {return b.amount;}
    var lo:u32=0;
    var hi:u32=length(keys)-1;
    for i in 0..32 {
        if hi>lo+1 {
            let mid=lo+quot_or(hi-lo,2,0);
            if keys.at_or(mid,b).at>time {hi=mid;} else {lo=mid;}
        }
    }
    let left=keys.at_or(lo,a);
    let right=keys.at_or(hi,b);
    let phase=timing.ease((time-left.at)/(right.at-left.at),left.ease,[]);
    return m.clamp(r.mix(left.amount,right.amount,phase),0f64,1f64);
}
fn amount(layer:Layer,time:f64)->f64 {
    return if layer.enabled {evaluate(layer.keys,time)*layer.intensity} else {0f64};
}
pub fn at(layers:List<Layer>,time:f64)->List<f64> {
    return layers.map(fn(layer)=>amount(layer,time));
}
fn query(layer:Layer,time:f64,muted:Bool)->Read {
    let weight=if muted {0f64} else {amount(layer,time)};
    let start=math.max(0f64,time-layer.lookback);
    let span=time-start;
    var trail:Buffer<Ghost>=Buffer.empty();
    var sweep:Buffer<f64>=Buffer.empty();
    if weight>0f64&&span!=0f64 {
        for i in 0..12 {
            if i<layer.copies {
                let n=f64_from_u32(layer.copies);
                let age=f64_from_u32(layer.copies-i);
                let alpha=weight*layer.opacity*(1f64-0.65f64*(age-1f64)/n);
                trail=trail.push(Ghost{at:time-span*age/n,opacity:alpha});
            }
        }
        for i in 0..25 {
            if i<layer.samples {
                sweep=sweep.push(r.mix(start,time,f64_from_u32(i)/f64_from_u32(layer.samples-1)));
            }
        }
    }
    return Read{start:start,span:span,minimum:math.max(1e-7f64,layer.threshold*span),width:weight*layer.width,
        amount:weight,trail:trail.freeze(),sweep:sweep.freeze()};
}
pub fn plan(layers:List<Layer>,time:f64,muted:Bool)->List<Read> {
    return layers.map(fn(layer)=>query(layer,time,muted));
}

pub fn empty()->Box {
    let inf=math.infinity();
    return Box{lo:r.point(inf,inf,inf),hi:r.point(-inf,-inf,-inf)};
}
pub fn expand(box:Box,points:List<r.Point>)->Box {
    var lo:r.Point=box.lo;
    var hi:r.Point=box.hi;
    for p in points {
        lo=r.point(math.min(lo.x,p.x),math.min(lo.y,p.y),math.min(lo.z,p.z));
        hi=r.point(math.max(hi.x,p.x),math.max(hi.y,p.y),math.max(hi.z,p.z));
    }
    return Box{lo:lo,hi:hi};
}
pub fn geometry(b:Box,base:r.Point,axis:r.Point,height:f64,n:u32,limit:u32)->Shape {
    let count=if n<limit {n} else {limit};
    let rows:Buffer<u32>=Buffer.empty();
    let indices=repeat_until(count,rows,fn(out)=>false,fn(i)=>fn(out)=>
        out.push(number.uint32(f64_from_u32(i)*f64_from_u32(n)/f64_from_u32(count))));
    return Shape{center:m.lerp(b.lo,b.hi,0.5f64),size:r.sub(b.hi,b.lo),base:base,
        tip:m.mad(base,axis,height),indices:indices.freeze()};
}
pub fn motion(a:Section,b:Section)->f64 {
    return math.max(m.dist(a.base,b.base),m.dist(a.tip,b.tip));
}
pub fn moving(sections:List<Section>,minimum:f64)->Bool {
    var distance:f64=0f64;
    var prior:Section=sections.at_or(0,Section{base:r.zero(),tip:r.zero()});
    for section in sections {
        distance=distance+motion(prior,section);
        prior=section;
    }
    return distance>minimum;
}
pub fn warp(o:Parameters,size:r.Point,center:r.Point,basis:r.Matrix,current:r.Point,prior:r.Point,
            span:f64,weight:f64)->Warp {
    let velocity=if span!=0f64 {r.scale(r.sub(current,prior),1f64/span)} else {r.zero()};
    let speed=m.len(velocity);
    let inferred=speed>1e-8f64&&math.abs(m.det(basis))>1e-10f64;
    let axis=if !o.explicit&&inferred {m.unit(r.apply(m.inv(basis),velocity))} else {o.axis};
    let visible=o.explicit||(inferred&&speed>o.threshold);
    let scale=1f64+o.strength*weight;
    let smear=math.min(o.limit,math.max(0f64,speed-o.threshold)*o.gain)*weight;
    let extent=math.max(0.001f64,math.abs(axis.x)*size.x+math.abs(axis.y)*size.y+math.abs(axis.z)*size.z);
    return Warp{enabled:visible&&(if o.stretch {o.strength!=0f64} else {number.truthy(smear)}),
        axis:axis,stretch:scale,smear:smear,extent:extent,front:m.mad(center,axis,extent*0.5f64)};
}
