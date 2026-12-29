module Studio.ShadeStrands;

import "rig.ink" as r;
import "geometry_math.ink" as geom;
import "geometry_profile.ink" as ranges;
import "splats_frames.ink" as frames;
import "splats_strands.ink" as kernel;
import "splats_curve.ink" as tags;
import "studio_linked.ink" as linked;
import "shade_frames.ink" as carriers;
import "shade_dash.ink" as pattern;
import "shade_pbr.ink" as pbr;
import "shade_shadow_map.ink" as scene;

record Program {start:f64,end:f64,width:f64,opacity:f64,lifetime:Option<f64>,}
record Request {id:u32,time:f64,age:f64,u:f64,}
record Trail {width:f64,fade:f64,}
record Window {first:f64,last:f64,width:f64,fade:f64,direction:r.Point,}
record Source {
    shadows:List<u32>,optics:List<f32>,clips:List<f32>,windows:List<Option<Window>>,pattern:pattern.Path,
}
fn empty()->Source {return Source{shadows:[],optics:[],clips:[],windows:[],pattern:pattern.empty()};}
record Time {id:u32,span:kernel.Interval,program:Program,time:f64,direction:r.Point,}
fn timing(row:List<f64>,id:u32,program:Program,time:f64)->Time {
    let life=program.lifetime.fold(fn(v)=>v,fn(e)=>1f64);
    let span=kernel.interval(row.at_or(1,0f64),row.at_or(2,1f64),program.start,program.end,program.lifetime!=None,
        row.at_or(3,0f64),row.at_or(4,0f64),time,life);
    return Time{id:id,span:span,program:program,time:time,direction:pbr.point(row.drop(5))};
}
fn clock(rows:List<f64>,i:u32,programs:List<Option<Program>>,time:f64)->Option<Time> {
    let id=geom.unsigned(rows.at_or(8*i,0f64));
    if id==0 {return None;}
    let program=programs.at_or(id-1,None);
    return program.map(fn(p)=>timing(rows.drop(8*i).take(8),id,p,time));
}
fn timed(q:Time,trail:Trail)->Window {
    return Window{first:q.span.first,last:q.span.last,width:q.program.width*trail.width,
        fade:q.program.opacity*trail.fade,direction:q.direction};
}
// Each program state is sampled once at the requested frame. Trail
// envelopes are evaluated at the surviving interval's midpoint age.
pub fn animate(rows:List<f64>,programs:List<Option<Program>>,time:f64,read:fn(Request)->Trail)->List<Option<Window>> {
    var out:Buffer<Option<Window>>=Buffer.empty();
    for i in ranges.indices(quot_or(length(rows),8,0)) {
        let current=clock(rows,i,programs,time);
        let trail=current.fold(fn(q)=>if q.program.lifetime!=None && q.span.first<q.span.last {
            read(Request{id:q.id,time:time,age:q.span.age,u:q.span.u})
        } else {Trail{width:1f64,fade:1f64}},fn(e)=>Trail{width:1f64,fade:1f64});
        out=out.push(current.map(fn(q)=>timed(q,trail)));
    }
    return out.freeze();
}
fn marker(data:List<f32>,i:u32)->f64 {return frames.value(data,i*16+15);}
fn isCurve(data:List<f32>,i:u32)->Bool {
    let q=i*16;
    let tag=marker(data,i);
    let section=kernel.section(tag,tags.curveGroup(tag));
    return kernel.isRow(section,frames.value(data,q+11),frames.value(data,q+12),frames.value(data,q+13));
}
fn visible(q:Window)->Bool {return q.first<q.last && q.width>0f64 && q.fade>0f64;}
fn opacity(source:Source,i:u32,data:List<f32>,original:f64)->f64 {
    let optics=frames.value(source.optics,i);
    let alpha=if optics!=0f64 {(2f64-optics)*r.min(1f64,original/frames.value(data,16*i+3))} else {original};
    let window=source.windows.at_or(i,None);
    return window.fold(fn(q)=>if visible(q) {linked.timedOpacity(alpha,q.fade,marker(data,i))} else {0f64},fn(e)=>alpha);
}
record Clip {point:r.Point,normal:r.Point,}
fn clips(rows:List<f32>,i:u32,frame:frames.Frame)->List<Clip> {
    if i*12>=length(rows) {return [];}
    var planes:Buffer<Clip>=Buffer.empty();
    for k in 0..2 {
        let off=i*12+k*6;
        let normal=r.apply(frame.covector,frames.triple(rows,off+3));
        let size=geom.len(normal);
        if size>0f64 {
            let delta=r.apply(frame.basis.anchor,frames.triple(rows,off));
            planes=planes.push(Clip{point:r.add(frame.position,delta),normal:geom.divide(normal,size)});
        }
    }
    return planes.freeze();
}
fn posed(data:List<f32>,index:u32,c:r.Matrix)->List<f32> {
    var row:Buffer<f32>=buffer(data.drop(index*16).take(16));
    row=row.set(4,f32_from_f64(c.x.x)).set(5,f32_from_f64(c.x.y)).set(6,f32_from_f64(c.x.z));
    return row.set(8,f32_from_f64(c.y.y)).set(9,f32_from_f64(c.y.z)).set(10,f32_from_f64(c.z.z)).freeze();
}
record Strand {
    start:r.Point,end:r.Point,axis:r.Point,length:f64,radius:f64,support:f64,
    profiled:Bool,major:r.Point,minor:r.Point,flat:Bool,beta:Bool,group:f64,
    opacity:f64,tau:f64,clips:List<Clip>,dash:Option<pattern.Pattern>,
}
fn trim(source:Source,index:u32,frame:frames.Frame,axis:r.Point)->Window {
    let whole=Window{first:0f64,last:1f64,width:1f64,fade:1f64,direction:r.zero()};
    let q=source.windows.at_or(index,None).fold(fn(v)=>v,fn(e)=>whole);
    let direction=r.apply(frame.basis.anchor,q.direction);
    if r.dot(direction,axis)<0f64 {return Window{..q,first:1f64-q.last,last:1f64-q.first};}
    return q;
}
fn compose(source:Source,i:u32,frame:frames.Frame,span:carriers.Span,alpha:f64,marker0:f64)->Option<Strand> {
    let s=span.shape;
    let window=trim(source,i,frame,s.axis);
    if !visible(window) {return None;}
    let length0=(window.last-window.first)*2f64*s.half;
    if !(length0>0f64) {return None;}
    let start=geom.mad(frame.position,s.axis,(2f64*window.first-1f64)*s.half);
    let end=geom.mad(frame.position,s.axis,(2f64*window.last-1f64)*s.half);
    let radius=s.radius*window.width;
    let attached=pattern.attach(source.pattern,i,frame.basis.anchor,s.axis,frame.position,s.half);
    let beta=span.group==0f64 && -161291.375f64-marker0>=3f64;
    return Some(Strand{start:start,end:end,axis:s.axis,length:length0,radius:radius,support:radius*span.support,
        profiled:span.section!=0f64,major:s.major,minor:s.minor,flat:span.section==2f64,beta:beta,group:span.group,
        opacity:alpha,tau:kernel.tau(alpha),clips:clips(source.clips,i,frame),dash:attached});
}
fn build(source:Source,i:u32,data:List<f32>,frame:frames.Frame,alpha:f64)->Option<Strand> {
    let row=posed(data,i,frame.covariance);
    let shape=carriers.span(row,0,1f64);
    return shape.fold(fn(s)=>compose(source,i,frame,s,alpha,marker(data,i)),fn(e)=>None);
}
record Projected {strand:Strand,box:scene.Bounds,eye:f64,}
fn project(s:Strand,basis:r.Matrix)->Projected {
    // The shadow camera is orthographic with near=-Infinity, unit focal
    // length, and no projected-width simplification.
    let a=r.apply(basis,s.start);
    let raw=r.apply(basis,s.end);
    let b=r.add(a,r.sub(raw,a));
    let d=r.point(s.support,s.support,0f64);
    let box=scene.union(scene.Bounds{lo:r.sub(a,d),hi:r.add(a,d)},scene.Bounds{lo:r.sub(b,d),hi:r.add(b,d)});
    let eye=a.z+r.max(0f64,s.length*r.dot(s.axis,basis.z))+6f64*s.radius+1e-4f64;
    return Projected{strand:s,box:box,eye:eye};
}
