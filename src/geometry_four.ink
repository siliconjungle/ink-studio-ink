module StudioGeometryFour;
import "rig.ink" as r;
import "geometry_profile.ink" as p;
import "js_math.ink" as math;

record Rotation {i:u32,j:u32,angle:f64,}
record Turn {i:u32,j:u32,cosine:f64,sine:f64,}
record Frame {normal:List<f64>,offset:f64,axes:List<List<f64>>,}
record Basis {frame:Frame,error:String,}
record View {turns:List<Turn>,plane:Frame,}

fn at(v:List<f64>,i:u32)->f64 {return v.at_or(i,0f64);}
fn point(v:List<f64>)->r.Point {return r.point(at(v,0),at(v,1),at(v,2));}
fn zero()->List<f64> {return [0f64,0f64,0f64,0f64];}
fn unit()->List<List<f64>> {
    return [[1f64,0f64,0f64,0f64],[0f64,1f64,0f64,0f64],[0f64,0f64,1f64,0f64],[0f64,0f64,0f64,1f64]];
}
fn finite(v:List<f64>)->Bool {return length(v.filter(fn(x)=>!is_finite(x)))==0;}
fn dot(a:List<f64>,b:List<f64>)->f64 {
    var total:f64=0f64;
    var i:u32=0;
    for x in a {
        total=total+x*at(b,i);
        i=i+1;
    }
    return total;
}
fn scale(a:List<f64>,s:f64)->List<f64> {return a.map(fn(x)=>x*s);}
fn sub(a:List<f64>,b:List<f64>)->List<f64> {
    return a.map_indexed(fn(i)=>fn(x)=>x-at(b,i));
}
fn mad(a:List<f64>,b:List<f64>,s:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(x)=>x+at(b,i)*s);
}
fn residual(v:List<f64>,axes:List<List<f64>>)->List<f64> {
    return foldl(axes,v,fn(axis)=>fn(q)=>mad(q,axis,-dot(q,axis)));
}
// The same incremental Gram-Schmidt pass finds affine dimension in four
// dimensions and classifies tangent sections after projection to three.
fn span(points:List<List<f64>>,epsilon:f64)->List<List<f64>> {
    let base=points.at_or(0,[]);
    var axes:List<List<f64>>=[];
    for v in points {
        if length(axes)<length(base) {
            let q=residual(sub(v,base),axes);
            let size=math.hypot_all(q);
            if size>epsilon {axes=axes.concat([scale(q,1f64/size)]);}
        }
    }
    return axes;
}

pub fn rotation(planes:List<Rotation>)->List<Turn> {
    return planes.map(fn(row)=>Turn{i:row.i,j:row.j,cosine:math.cos(row.angle),sine:math.sin(row.angle)});
}
fn planar(v:List<f64>,row:Turn,sign:f64)->List<f64> {
    let a=at(v,row.i);
    let b=at(v,row.j);
    let x=row.cosine*a-sign*row.sine*b;
    let y=sign*row.sine*a+row.cosine*b;
    return v.map_indexed(fn(i)=>fn(old)=>if i==row.i {x} else {if i==row.j {y} else {old}});
}
pub fn apply(turns:List<Turn>,v:List<f64>)->List<f64> {
    return foldl(turns,v,fn(t)=>fn(q)=>planar(q,t,1f64));
}
pub fn inverse(turns:List<Turn>,v:List<f64>)->List<f64> {
    let none=Turn{i:0,j:1,cosine:1f64,sine:0f64};
    return repeat_until(length(turns),v,fn(q)=>false,
        fn(i)=>fn(q)=>planar(q,turns.at_or(length(turns)-i-1,none),-1f64));
}
fn fail(why:String)->Basis {
    return Basis{frame:Frame{normal:[],axes:[],offset:0f64},error:why};
}
pub fn frame(normal:List<f64>,offset:f64,supplied:List<List<f64>>,custom:Bool)->Basis {
    let size=math.hypot_all(normal);
    if size<=1e-12f64||!is_finite(size) {return fail("a frame needs a nonzero normal and finite offset");}
    if custom&&length(supplied)!=3 {return fail("frame axes need three independent in-plane directions");}
    let n=scale(normal,1f64/size);
    let candidates=if custom {supplied} else {unit()};
    var axes:List<List<f64>>=[];
    for v in candidates {
        if length(axes)<3 {
            let q=residual(v,[n].concat(axes));
            let len=math.hypot_all(q);
            if len>1e-9f64 {axes=axes.concat([scale(q,1f64/len)]);}
        }
    }
    if length(axes)!=3 {return fail("frame axes must span the plane");}
    return Basis{frame:Frame{normal:n,offset:offset,axes:axes},error:""};
}
pub fn depth(frame:Frame,v:List<f64>)->f64 {return dot(v,frame.normal)-frame.offset;}
pub fn project(frame:Frame,v:List<f64>)->List<f64> {return frame.axes.map(fn(axis)=>dot(v,axis));}
pub fn embed(frame:Frame,v:List<f64>,depth:f64)->List<f64> {
    let height=frame.offset+depth;
    if !is_finite(height) {return [];}
    var q:List<f64>=scale(frame.normal,height);
    for i in 0..3 {q=mad(q,frame.axes.at_or(i,[]),at(v,i));}
    return q;
}

pub fn distances(lo:f64,hi:f64,samples:u32)->List<f64> {
    return p.indices(samples).map(fn(i)=>lo+(hi-lo)*f64_from_u32(i)/f64_from_u32(samples-1));
}
fn sample(view:View,v:List<f64>,d:f64)->List<f64> {
    let q=embed(view.plane,v,d);
    if !finite(q) {return [0f64];}
    return inverse(view.turns,q);
}
pub fn probes(view:View,v:List<f64>,depths:List<f64>)->List<List<f64>> {
    return depths.map(fn(d)=>sample(view,v,d));
}
pub fn combine(values:List<f64>,mode:String)->f64 {
    let first=at(values,0);
    if mode=="min" {return foldl(values,first,fn(v)=>fn(t)=>math.min(t,v));}
    if mode=="max" {return foldl(values,first,fn(v)=>fn(t)=>math.max(t,v));}
    let n=f64_from_u32(length(values));
    return foldl(values,0f64,fn(v)=>fn(t)=>t+v/n);
}
