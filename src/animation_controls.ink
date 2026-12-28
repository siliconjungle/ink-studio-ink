module StudioAnimationControls;
import "animation_clip.ink" as c;
import "animation_pose.ink" as pose;
import "animation_timing.ink" as t;
import "rig.ink" as r;
import "js_math.ink" as math;

record Swap {time:f64,part:u32,}
record Group {parts:List<u32>,active:Option<u32>,keys:List<Swap>,}
pub fn solo(g:Group,time:f64)->u32 {
    let n=pose.solo(g.keys.map(fn(k)=>k.time),time);
    if n==0 {return g.active.fold(fn(v)=>v,fn(unit)=>g.parts.at_or(0,0));}
    return g.keys.at_or(n-1,Swap{time:0f64,part:0}).part;
}
pub fn soloPose(g:Group,time:f64,initial:List<c.Value>)->List<c.Value> {
    let id=solo(g,time);
    var values:List<c.Value>=initial;
    for part in g.parts {values=c.put(values,c.Value{part:part,channel:"show",v:[if part==id {1f64} else {0f64}]});}
    return values;
}
record Axis {source:c.Clip,invert:Bool,}
fn scrub(v:List<c.Value>,a:Axis,h:f64)->List<c.Value> {
    let time=pose.control(h,a.invert,a.source.duration);
    return c.add(v,c.sampleAt(a.source,time,false,true),1f64);
}
pub fn joystick(x:Option<Axis>,y:Option<Axis>,handle:List<f64>,base:List<c.Value>)->List<c.Value> {
    let first=x.fold(fn(a)=>scrub(base,a,handle.at_or(0,0f64)),fn(unit)=>base);
    return y.fold(fn(a)=>scrub(first,a,handle.at_or(1,0f64)),fn(unit)=>first);
}
record Limit {enabled:Bool,multiplier:f64,offset:f64,min:Option<f64>,max:Option<f64>,}
record Copy {part:u32,channel:String,source:Option<u32>,owner:Bool,axes:List<Limit>,}
pub fn unrestricted()->Limit {return Limit{enabled:true,multiplier:1f64,offset:0f64,min:None,max:None};}
fn axis(v:f64,l:Limit,enabled:Bool)->pose.Channel {
    return pose.Channel{use:enabled&&l.enabled,value:v,multiplier:l.multiplier,offset:l.offset,
        lo:l.min.fold(fn(n)=>n,fn(unit)=>-math.infinity()),hi:l.max.fold(fn(n)=>n,fn(unit)=>math.infinity())};
}
pub fn copy(values:List<c.Value>,q:Copy,w:f64)->List<c.Value> {
    if w==0f64 {return values;}
    let scale=t.multiplies(q.channel);
    let rest=if scale {1f64} else {0f64};
    let fallback=[rest,rest,rest];
    let own=c.get(values,q.part,q.channel,fallback);
    let source=q.source.fold(fn(id)=>c.get(values,id,q.channel,fallback),fn(unit)=>fallback);
    let axes=source.map_indexed(fn(i)=>fn(v)=>axis(v,q.axes.at_or(i,unrestricted()),q.source!=None));
    return c.put(values,c.Value{part:q.part,channel:q.channel,v:pose.copy(own,axes,q.owner,scale,w)});
}
pub fn param(keys:List<t.Key>,time:f64,fallback:f64)->f64 {return t.keys(keys,time,[fallback]).at_or(0,fallback);}
pub fn poseAt(time:f64,keys:List<List<f64>>)->List<f64> {
    if length(keys)==0 {return [];}
    let first=keys.at_or(0,[]);
    var a:List<f64>=first;
    var b:List<f64>=keys.at_or(length(keys)-1,[]);
    var prev:List<f64>=first;
    var found:Bool=false;
    for k in keys.drop(1) {
        if !found&&time<=k.at_or(0,0f64) {a=prev;b=k;found=true;}
        prev=k;
    }
    return t.pose(time,a,b);
}
record Dynamic {enabled:Bool,timed:Bool,delay:f64,duration:f64,pingpong:Bool,easing:String,speed:f64,damping:f64,amounts:List<List<t.Key>>,}
pub fn dynamicDefaults()->Dynamic {
    return Dynamic{enabled:true,timed:false,delay:0f64,duration:1f64,pingpong:false,easing:"smooth",speed:5f64,damping:5f64,amounts:[]};
}
// x, y, rotation, scaleX, scaleY, skewX, skewY in the authored order.
pub fn dynamic(d:Dynamic,time:f64)->List<f64> {
    let rest=[0f64,0f64,0f64,1f64,1f64,0f64,0f64];
    if !d.enabled||time<d.delay {return rest;}
    let age=time-d.delay;
    let dur=r.max(d.duration,0.001f64);
    let w=if d.timed {t.timed(age,dur,d.pingpong,d.easing)} else {t.wave(age,dur,d.speed,d.damping)};
    return rest.map_indexed(fn(i)=>fn(v)=>t.channel(param(d.amounts.at_or(i,[]),time,0f64),v==1f64,w));
}
record Path {points:List<List<f64>>,distances:List<f64>,total:f64,closed:Bool,}
fn segment(out:Buffer<List<f64>>,points:List<List<f64>>,i:u32,closed:Bool,parameters:List<f64>,curve:f64)->Buffer<List<f64>> {
    let n=length(points);
    let prev=points.at_or(if i>0 {i-1} else {if closed {n-1} else {0}},[]);
    let a=points.at_or(i,[]);
    let b=points.at_or(rem_or(i+1,n,0),[]);
    let next=points.at_or(if closed {rem_or(i+2,n,0)} else {i+2},b);
    var rows:Buffer<List<f64>>=out;
    for u in parameters {
        rows=rows.push(t.cardinal(prev,a,b,next,u,curve));
    }
    return rows;
}
fn samples(points:List<List<f64>>,closed:Bool,steps:u32,curve:f64)->List<List<f64>> {
    if length(points)<2||curve==0f64 {return points;}
    let parameters=buffer_fill(steps,0).freeze().map_indexed(fn(k)=>fn(unit)=>f64_from_u32(k)/f64_from_u32(steps));
    var out:Buffer<List<f64>>=Buffer.empty();
    var i:u32=0;
    for row in points {
        if closed||i+1<length(points) {out=segment(out,points,i,closed,parameters,curve);}
        else {out=out.push(row);}
        i=i+1;
    }
    return out.freeze();
}
pub fn path(input:List<List<f64>>,closed:Bool,steps:u32,curve:f64)->Path {
    let rows=samples(input,closed,if steps==0 {8} else {steps},curve);
    let first=rows.at_or(0,[]);
    let points=if closed&&length(rows)>0 {rows.concat([first])} else {rows};
    var last:List<f64>=first;
    var total:f64=0f64;
    var distances:Buffer<f64>=Buffer.empty();
    for row in points {
        total=total+t.distance(last,row);
        distances=distances.push(total);
        last=row;
    }
    return Path{points:points,distances:distances.freeze(),total:if total>0f64 {total} else {1e-9f64},closed:closed};
}
pub fn at(p:Path,distance:f64)->t.PathSample {
    if length(p.points)==0 {return t.PathSample{p:[],tan:[]};}
    let d=t.wrap(distance,p.total,p.closed);
    var lo:u32=0;
    var hi:u32=length(p.points)-1;
    while hi-lo>1 limit 32 {
        let mid=lo+quot_or(hi-lo,2,0);
        if p.distances.at_or(mid,0f64)<=d {lo=mid;} else {hi=mid;}
    }
    return t.sample(p.points.at_or(lo,[]),p.points.at_or(hi,[]),p.distances.at_or(lo,0f64),p.distances.at_or(hi,0f64),d);
}
