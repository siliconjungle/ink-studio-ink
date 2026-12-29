module Studio.DioramaFrames;
import "std:json" as j;
import "rig.ink" as r;
import "portsky_diorama.ink" as sky;
import "portauthor_imports.ink" as graph;
import "portauthor_references.ink" as refs;
import "portauthor_document.ink" as data;
import "portauthor_assets.ink" as assets;
import "portscene_services.ink" as service;

// The pivot is optional until a solid supplies its own center. None for
// the entire transform is different from a null or empty authored value.
record Transform {translation:r.Point,rotation:r.Point,scale:f64,pivot:Option<r.Point>,}
record Frame {basis:r.Matrix,scale:f64,mesh:r.Transform,}
fn identity()->Transform {return Transform{translation:r.zero(),rotation:r.zero(),scale:1f64,pivot:None};}
fn field(row:j.Json,key:String)->Option<j.Json> {return j.lookup(data.fields(row),key);}
fn pointValue(value:j.Json)->Option<r.Point> {
    let v=assets.numbers(value);
    return if length(v)==3 && foldl(v,true,fn(x)=>fn(ok)=>ok && is_finite(x)) {Some(graph.vec(v,0))} else {None};
}
fn vector(row:j.Json,key:String)->List<f64> {
    return if data.has(row,key) {assets.numbers(data.get(row,key))} else {[0f64,0f64,0f64]};
}
pub fn solidTransform(raw:Option<j.Json>)->Result<Option<Transform>,String> {
    if raw==None {return Ok(None);}
    let row=raw.fold(fn(x)=>x,fn(u)=>j.null());
    if !refs.only(row,["translation","rotation","scale","pivot"]) {
        return Err("A solid transform supports translation, rotation, scale and pivot");
    }
    let at=vector(row,"translation");
    let turn=vector(row,"rotation");
    let center=vector(row,"pivot");
    let k=assets.num(row,"scale",1f64);
    if !sky.valid(at,turn,k,center) {return Err("A transform needs finite XYZ vectors and uniform scale from 0.02 to 20");}
    let pivot:Option<r.Point>=if data.has(row,"pivot") {Some(graph.vec(center,0))} else {None};
    return Ok(Some(Transform{translation:graph.vec(at,0),rotation:graph.vec(turn,0),scale:k,pivot:pivot}));
}

// Directions use the unscaled basis. Mesh vertices get scale and offset.
pub fn affine(basis:r.Matrix,scale:f64,offset:r.Point)->Frame {
    let m=r.axes(r.scale(basis.x,scale),r.scale(basis.y,scale),r.scale(basis.z,scale));
    return Frame{basis:basis,scale:scale,mesh:r.Transform{axes:m,offset:offset}};
}
pub fn direction(f:Frame,v:r.Point)->r.Point {return r.apply(f.basis,v);}
pub fn point(f:Frame,v:r.Point)->r.Point {return r.add(f.mesh.offset,r.scale(direction(f,v),f.scale));}
fn packed(f:sky.Frame)->Frame {
    let b=f.basis;
    return affine(r.axes(graph.vec(b,0),graph.vec(b,3),graph.vec(b,6)),f.scale,graph.vec(f.offset,0));
}
fn pivot(t:Transform,fallback:Option<r.Point>)->r.Point {
    return t.pivot.fold(fn(p)=>p,fn(u)=>fallback.fold(fn(p)=>p,fn(v)=>r.zero()));
}
fn build(t:Transform,fallback:Option<r.Point>)->Frame {
    let p=pivot(t,fallback);
    return packed(sky.authored(graph.nums(t.translation),graph.nums(t.rotation),t.scale,graph.nums(p)));
}
pub fn authored(raw:Option<j.Json>,fallback:Option<r.Point>)->Result<Frame,String> {
    let t=solidTransform(raw)?;
    return Ok(build(t.fold(fn(a)=>a,fn(u)=>identity()),fallback));
}
pub fn reflection(origin:r.Point,normal:r.Point)->Frame {
    return packed(sky.reflection(graph.nums(origin),graph.nums(normal)));
}
pub fn inverse(f:Frame)->Frame {
    let basis=r.transpose(f.basis);
    let scale=1f64/f.scale;
    return affine(basis,scale,r.scale(r.apply(basis,f.mesh.offset),-scale));
}
pub fn compose(outer:Frame,inner:Frame)->Frame {
    return affine(r.multiply(outer.basis,inner.basis),outer.scale*inner.scale,point(outer,inner.mesh.offset));
}
pub fn transform(f:Frame)->Transform {
    let source=sky.Frame{basis:graph.matrix(f.basis),scale:f.scale,offset:graph.nums(f.mesh.offset)};
    let t=sky.transform(source);
    return Transform{translation:graph.vec(t.translation,0),rotation:graph.vec(t.rotation,0),scale:t.scale,pivot:Some(r.zero())};
}

// A rest frame can be anisotropic. The authored pose is applied first,
// followed by the scene-graph transform, including its range checks.
fn checked(frame:graph.Frame)->Result<r.Transform,String> {
    if frame.error!="" {return Err(frame.error);}
    return Ok(frame.value);
}
fn local(solid:j.Json)->Result<Frame,String> {
    return authored(field(solid,"transform"),pointValue(data.get(solid,"at")));
}
pub fn rest(solid:j.Json)->Result<r.Transform,String> {
    let rigid=local(solid)?;
    if !data.has(solid,"restAffine") {return Ok(rigid.mesh);}
    let carrier=checked(graph.transform(data.get(solid,"restAffine")))?;
    return checked(graph.checked(service.compose(carrier,rigid.mesh)));
}
