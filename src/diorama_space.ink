module Studio.DioramaSpace;
import "std:json" as j;
import "rig.ink" as r;
import "diorama_frames.ink" as frames;
import "portauthor_document.ink" as d;
import "portauthor_imports.ink" as graph;
import "geometry_math.ink" as geom;
import "sculpt_transform.ink" as sculpt;
import "js_math.ink" as m;

// The builder rotates each axis in roll, tilt, yaw order. Retain the
// pivot form for chart projections, including the inverse operation order.
fn rotated(v:r.Point,t:r.Point)->r.Point {
    let x=v.x*m.cos(t.z)-v.y*m.sin(t.z);
    let y=v.x*m.sin(t.z)+v.y*m.cos(t.z);
    let h=y*m.cos(t.y)-v.z*m.sin(t.y);
    let z=y*m.sin(t.y)+v.z*m.cos(t.y);
    return r.point(x*m.cos(t.x)+z*m.sin(t.x),h,-x*m.sin(t.x)+z*m.cos(t.x));
}
pub fn axes(angles:r.Point)->r.Matrix {
    let basis=r.identity();
    return r.axes(rotated(basis.x,angles),rotated(basis.y,angles),rotated(basis.z,angles));
}
record Uniform {basis:r.Matrix,scale:f64,pivot:r.Point,translated:r.Point,}
record Space {rigid:Option<Uniform>,affine:Option<sculpt.Space>,}
pub fn identity()->Space {return Space{rigid:None,affine:None};}
fn carrier(row:j.Json)->Result<Option<sculpt.Space>,String> {
    if !d.has(row,"restAffine") {return Ok(None);}
    let frame=frames.checked(graph.transform(d.get(row,"restAffine")))?;
    let result=sculpt.affine(frame)?;
    return Ok(Some(result));
}
pub fn resolveWith(row:j.Json,frame:fn(r.Point)->r.Matrix)->Result<Space,String> {
    let a=carrier(row)?;
    let rigid=frames.solidTransform(frames.field(row,"transform"))?;
    if rigid==None {return Ok(Space{rigid:None,affine:a});}
    let t=rigid.fold(fn(v)=>v,fn(u)=>frames.identity());
    let pivot=frames.pivot(t,frames.pointValue(d.get(row,"at")));
    let u=Uniform{basis:r.transpose(frame(t.rotation)),scale:t.scale,pivot:pivot,translated:r.add(pivot,t.translation)};
    return Ok(Space{rigid:Some(u),affine:a});
}
pub fn resolve(row:j.Json)->Result<Space,String> {return resolveWith(row,fn(v)=>axes(v));}
pub fn point(s:Space,p:r.Point)->r.Point {
    let q=s.rigid.fold(fn(t)=>geom.mad(t.translated,r.apply(t.basis,r.sub(p,t.pivot)),t.scale),fn(u)=>p);
    return s.affine.fold(fn(a)=>r.place(a.forward,q),fn(u)=>q);
}
pub fn direction(s:Space,v:r.Point)->r.Point {
    let q=s.rigid.fold(fn(t)=>r.apply(t.basis,v),fn(u)=>v);
    return s.affine.fold(fn(a)=>r.apply(a.forward.axes,q),fn(u)=>q);
}
pub fn inverse(s:Space,p:r.Point)->r.Point {
    let q=s.affine.fold(fn(a)=>r.place(a.back,p),fn(u)=>p);
    return s.rigid.fold(fn(t)=>geom.mad(t.pivot,r.apply(r.transpose(t.basis),r.sub(q,t.translated)),1f64/t.scale),fn(u)=>q);
}
// A normal is a covector. Pull it back with the transpose of the
// forward matrix. The rigid part does not re-normalize it.
pub fn inverseDirection(s:Space,v:r.Point)->r.Point {
    let q=s.affine.fold(fn(a)=>geom.unit(r.apply(r.transpose(a.forward.axes),v)),fn(u)=>v);
    return s.rigid.fold(fn(t)=>r.apply(r.transpose(t.basis),q),fn(u)=>q);
}
pub fn normal(s:Space,v:r.Point)->r.Point {
    let q=s.rigid.fold(fn(t)=>r.apply(t.basis,v),fn(u)=>v);
    return s.affine.fold(fn(a)=>geom.unit(r.apply(r.transpose(a.back.axes),q)),fn(u)=>q);
}
