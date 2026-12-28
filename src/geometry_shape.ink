module Studio.GeometryShape;

import "rig.ink" as v;
import "portmesh_solids.ink" as kernel;

// KIT.shape, k5-fields.js. Keep the editable parameters, not cached
// bounds. Capsule endpoints determine both its center and its reach.
// Axis normalization happens at construction, never during sampling.
record Shape {
    kind:String,c:v.Point,r:f64,h:v.Point,rd:f64,
    a:v.Point,b:v.Point,n:v.Point,d:f64,axis:v.Point,ang:f64,
}
pub fn all()->Shape {
    let z=v.zero();
    return Shape{kind:"all",c:z,r:0f64,h:z,rd:0f64,a:z,b:z,n:z,d:0f64,axis:z,ang:0f64};
}
pub fn sphere(c:v.Point,r:f64)->Shape {return Shape{..all(),kind:"sphere",c:c,r:r};}
pub fn box(c:v.Point,h:v.Point,rd:f64)->Shape {
    return Shape{..all(),kind:"box",c:c,h:h,rd:if rd==0f64 || is_nan(rd) {0f64} else {rd}};
}
pub fn capsule(a:v.Point,b:v.Point,r:f64)->Shape {return Shape{..all(),kind:"capsule",a:a,b:b,r:r};}
pub fn plane(n:v.Point,d:f64)->Shape {return Shape{..all(),kind:"plane",n:kernel.unit(n),d:d};}
pub fn cone(apex:v.Point,axis:v.Point,ang:f64)->Shape {
    return Shape{..all(),kind:"cone",c:apex,axis:kernel.unit(axis),ang:ang};
}
pub fn center(s:Shape)->v.Point {
    if s.kind=="capsule" {return kernel.center(s.a,s.b);}
    return s.c;
}
pub fn reach(s:Shape)->f64 {
    if s.kind=="sphere" {return s.r;}
    if s.kind=="box" {return kernel.magnitude(s.h);}
    if s.kind=="capsule" {return kernel.reach(s.a,s.b,s.r);}
    return 1e9f64;
}
fn xyz(p:v.Point)->List<f64> {return [p.x,p.y,p.z];}
pub fn sd(s:Shape,p:v.Point)->f64 {
    if s.kind=="sphere" {return kernel.sphere(p.x,p.y,p.z,xyz(s.c),s.r);}
    if s.kind=="box" {return kernel.box(p.x,p.y,p.z,xyz(s.c),xyz(s.h),s.rd);}
    if s.kind=="capsule" {return kernel.capsule(p,s.a,s.b,s.r);}
    if s.kind=="plane" {return kernel.plane(p.x,p.y,p.z,xyz(s.n),s.d);}
    if s.kind=="cone" {return kernel.cone(p,s.c,s.axis,s.ang);}
    return kernel.allDistance();
}

// The field is a value. Replace an item's shape and touch the edited
// field to invalidate consumers. Each evaluation returns its own output.
record Item {shape:Shape,color:v.Point,opacity:f64,displace:v.Point,invert:Bool,}
record Field {items:List<Item>,soft:f64,invert:Bool,version:u32,}
record Output {w:f64,color:v.Point,opacity:f64,displace:v.Point,}
fn white()->v.Point {return v.point(1f64,1f64,1f64);}
pub fn item(s:Shape)->Item {
    return Item{shape:s,color:white(),opacity:1f64,displace:v.zero(),invert:false};
}
pub fn field(items:List<Item>,soft:f64,invert:Bool)->Field {
    return Field{items:items,soft:if is_nan(soft) {0f64} else {soft},invert:invert,version:1};
}
pub fn touch(f:Field)->Field {return Field{..f,version:f.version+1};}
pub fn near(f:Field,p:v.Point)->Bool {
    if f.invert {return true;}
    var found:Bool=false;
    for it in f.items {
        if !found {
            let radius=reach(it.shape)+f.soft+0.01f64;
            let delta=v.sub(p,center(it.shape));
            found=it.invert || radius>1e8f64 || v.dot(delta,delta)<radius*radius;
        }
    }
    return found;
}
pub fn evaluate(f:Field,p:v.Point)->Output {
    var keep:f64=1f64;
    var sum:f64=0f64;
    var rgb:v.Point=v.zero();
    var opacity:f64=0f64;
    var motion:v.Point=v.zero();
    for it in f.items {
        let raw=sd(it.shape,p);
        let d=if it.invert {-raw} else {raw};
        let weight=if f.soft>0f64 {v.sat(0.5f64-d/(2f64*f.soft))} else {if d<0f64 {1f64} else {0f64}};
        if weight>0f64 {
            keep=keep*(1f64-weight);
            sum=sum+weight;
            rgb=v.add(rgb,v.scale(it.color,weight));
            opacity=opacity+it.opacity*weight;
            motion=v.add(motion,v.scale(it.displace,weight));
        }
    }
    let covered=1f64-keep;
    let w=if f.invert {1f64-covered} else {covered};
    if sum>0f64 {
        // Displacements add. Only the colour and opacity are means.
        return Output{w:w,color:v.point(rgb.x/sum,rgb.y/sum,rgb.z/sum),opacity:opacity/sum,displace:motion};
    }
    let first=if f.invert {f.items.at_or(0,item(all()))} else {item(all())};
    return Output{w:w,color:first.color,opacity:first.opacity,displace:v.zero()};
}
