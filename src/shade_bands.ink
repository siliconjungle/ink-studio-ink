module Studio.ShadeBands;

import "std:json" as j;
import "pixel_values.ink" as v;
import "portauthor_document.ink" as doc;
import "portcolor_core.ink" as color;
import "portlook_core.ink" as brush;
import "surface_look.ink" as surface;
import "rig.ink" as r;

// ShadowBandPaint consumed by PBR diffuse ramps. Every path terminates
// in a zero-length segment, including a single dab.
record Segment {start:r.Point,delta:r.Point,inverse:f64,}
record Stroke {min:r.Point,max:r.Point,radius:f64,softness:f64,bias:f64,segments:List<Segment>,}
fn xyz(p:r.Point)->Bool {
    return color.within(p.x,-1e6f64,1e6f64) && color.within(p.y,-1e6f64,1e6f64) && color.within(p.z,-1e6f64,1e6f64);
}
fn segment(a:r.Point,b:r.Point)->Segment {
    let d=r.sub(b,a);
    return Segment{start:a,delta:d,inverse:brush.inverse(d.x,d.y,d.z)};
}
fn lower(a:r.Point,b:r.Point)->r.Point {
    return r.point(brush.minBound(a.x,b.x),brush.minBound(a.y,b.y),brush.minBound(a.z,b.z));
}
fn upper(a:r.Point,b:r.Point)->r.Point {
    return r.point(brush.maxBound(a.x,b.x),brush.maxBound(a.y,b.y),brush.maxBound(a.z,b.z));
}
fn build(points:List<r.Point>,radius:f64,softness:f64,bias:f64)->Stroke {
    let first=points.at_or(0,r.zero());
    let lo=foldl(points,first,fn(p)=>fn(a)=>lower(a,p));
    let hi=foldl(points,first,fn(p)=>fn(a)=>upper(a,p));
    let padding=r.point(radius,radius,radius);
    let segments=points.map_indexed(fn(i)=>fn(p)=>segment(p,points.at_or(i+1,p)));
    return Stroke{min:r.sub(lo,padding),max:r.add(hi,padding),radius:radius,softness:softness,bias:bias,segments:segments};
}
fn stroke(raw:j.Json)->Result<Stroke,String> {
    let fields=v.fields(raw);
    if !doc.object(raw) || !v.only(fields,["points","radius","bias","softness"]) {
        return Err("Shadow band paint needs points, radius, bias and optional softness");
    }
    let bias=v.number(v.get(fields,"bias"));
    if !color.within(bias,-1f64,1f64) {return Err("Shadow band paint needs bias in [-1, 1]");}
    let points=v.items(v.get(fields,"points")).map(fn(p)=>surface.vector(p));
    let radius=v.number(v.get(fields,"radius"));
    let softness=surface.value(fields,"softness",0.16f64);
    if length(points)==0 || length(points)>1024 || !color.within(radius,1e-5f64,1e4f64) ||
        !color.unit(softness) || length(points.filter(fn(p)=>!xyz(p)))>0 {
        return Err("A surface paint stroke needs finite XYZ points, positive radius and softness in [0, 1]");
    }
    return Ok(build(points,radius,softness,bias));
}
fn add(state:Result<List<Stroke>,String>,item:j.Json)->Result<List<Stroke>,String> {
    let current=state?;
    let mark=stroke(item)?;
    return Ok(current.concat([mark]));
}
fn prepare(raw:j.Json,active:Bool)->Result<List<Stroke>,String> {
    let items=v.items(raw);
    if !j.elements(raw).fold(fn(xs)=>true,fn(e)=>false) || length(items)>256 {
        return Err("Surface paint needs a list of up to 256 strokes");
    }
    var path:Result<List<Stroke>,String>=Ok([]);
    for item in items {path=add(path,item);}
    let marks=path?;
    return Ok(if active {marks} else {[]});
}
fn distance(mark:Segment,p:r.Point)->f64 {
    let d=mark.delta;
    let q=r.sub(p,mark.start);
    let t=brush.along(q.x,d.x,q.y,d.y,q.z,d.z,mark.inverse);
    return brush.distance(q.x,t,d.x,q.y,d.y,q.z,d.z);
}
fn weight(mark:Stroke,p:r.Point)->f64 {
    let lo=mark.min;
    let hi=mark.max;
    if brush.outsideBrush(p.x,lo.x,hi.x,p.y,lo.y,hi.y,p.z,lo.z,hi.z) {return 0f64;}
    let rr=mark.radius*mark.radius;
    let nearest=foldl(mark.segments,rr,fn(s)=>fn(best)=>brush.nearest(best,distance(s,p)));
    if nearest>=rr {return 0f64;}
    return brush.brush(brush.falloff(mark.softness,nearest,mark.radius));
}
pub fn read(marks:List<Stroke>,position:r.Point)->f64 {
    var value:f64=0f64;
    for mark in marks {
        let alpha=weight(mark,position);
        if alpha>0f64 {value=brush.bias(alpha,mark.bias,value);}
    }
    return value;
}
fn texel(rows:Buffer<f32>,p:r.Point,k:f64)->Buffer<f32> {
    return rows.push(f32_from_f64(p.x)).push(f32_from_f64(p.y)).push(f32_from_f64(p.z)).push(f32_from_f64(k));
}
fn pack(marks:List<Stroke>,before:Buffer<f32>)->Buffer<f32> {
    if length(marks)==0 {return before;}
    var rows:Buffer<f32>=before.push(f32_from_f64(f64_from_u32(length(marks)))).push(0.0).push(0.0).push(0.0);
    for mark in marks {
        rows=texel(rows,mark.min,mark.radius);
        rows=texel(rows,mark.max,mark.softness);
        rows=rows.push(f32_from_f64(f64_from_u32(length(mark.segments)))).push(f32_from_f64(mark.bias)).push(0.0).push(0.0);
        for edge in mark.segments {
            rows=texel(rows,edge.start,edge.inverse);
            rows=texel(rows,edge.delta,0f64);
        }
    }
    return rows;
}
