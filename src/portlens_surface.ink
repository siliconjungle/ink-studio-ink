module StudioLensSurface;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "js_number.ink" as n;
import "js_math.ink" as m;

record Part {axes:r.Matrix,normal:r.Matrix,valid:Bool,}
pub fn part(a:r.Matrix)->Part {
    let valid=m.abs(g.det(a))>1e-10f64;
    return Part{axes:a,normal:if valid {r.transpose(g.inv(a))} else {r.identity()},valid:valid};
}
pub fn plain(code:f64)->Bool {return n.remainder(n.round(code),16f64)==0f64;}
fn matrix(c:List<f64>)->r.Matrix {
    let a=c.at_or(0,0f64);
    let b=c.at_or(1,0f64);
    let d=c.at_or(2,0f64);
    let e=c.at_or(3,0f64);
    let f=c.at_or(4,0f64);
    let h=c.at_or(5,0f64);
    return r.axes(r.point(a,b,d),r.point(b,e,f),r.point(d,f,h));
}
pub fn pose(a:r.Matrix,t:r.Point,p:r.Point,c:List<f64>)->List<f64> {
    let q=r.add(r.apply(a,p),t);
    let s=r.multiply(r.multiply(a,matrix(c)),r.transpose(a));
    return [q.x,q.y,q.z,s.x.x,s.x.y,s.x.z,s.y.y,s.y.z,s.z.z];
}
fn fallback(c:List<f64>)->r.Point {
    let s=matrix(c);
    let x=r.cross(s.y,s.z);
    let y=r.cross(s.z,s.x);
    let z=r.cross(s.x,s.y);
    let best=if g.len(x)>g.len(y)*1.00001f64 {x} else {y};
    return g.unit(if g.len(z)>g.len(best)*1.00001f64 {z} else {best});
}
pub fn normal(c:List<f64>,plain:Bool,pix:Bool,p:r.Point,meta:r.Point,surface:r.Point,animated:Bool,v:r.Point,part:Part)->r.Point {
    let source=if pix {p} else {if meta.x!=0f64 || meta.y!=0f64 || meta.z!=0f64 {meta} else {surface}};
    let size=m.hypot_all([source.x,source.y,source.z]);
    if (plain && !(size>1e-8f64)) || (!plain && !animated) {return fallback(c);}
    let local=if plain {g.divide(source,size)} else {v};
    if !part.valid {return local;}
    let q=r.apply(part.normal,local);
    let len=m.hypot_all([q.x,q.y,q.z]);
    return if len>1e-9f64 {g.divide(q,len)} else {r.point(0f64,1f64,0f64)};
}
