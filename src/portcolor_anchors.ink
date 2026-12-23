module StudioMaterialAnchors;
import "portcolor_texraised.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Anchor {position:List<f64>,normal:List<f64>,covariance:List<f64>,color:u32,alpha:f64,}
pub fn sample()->Anchor {
    return Anchor{position:[0f64,0f64,0f64],normal:[0f64,1f64,0f64],
        covariance:[0.0004f64,0f64,0f64,0.0004f64,0f64,0.0004f64],color:16777215,alpha:1f64};
}
pub fn from_hex(x:u32)->u32 {
    return (wrapping_shr(x,16)&255)+(x&65280)+wrapping_shl(x&255,16);
}
pub fn from_rgb(red:f64,green:f64,blue:f64)->f64 {
    return n.round(red*255f64)+n.round(green*255f64)*256f64+n.round(blue*255f64)*65536f64;
}
pub fn covariance(a:f64,b:f64,c:f64,d:f64,e:f64,f:f64)->Bool {
    if a<0f64||d<0f64||f<0f64||a*d-b*b< -1e-12f64||a*f-c*c< -1e-12f64||d*f-e*e< -1e-12f64 {return false;}
    return !(a*d*f+2f64*b*c*e-a*e*e-d*c*c-f*b*b< -1e-16f64);
}
pub fn valid(a:List<f64>)->Bool {return !(m.hypot_all(a)<1e-10f64);}
fn v(a:List<f64>,i:u32)->f64 {return a.at_or(i,0f64);}
fn norm(a:List<f64>)->List<f64> {
    let size=m.hypot_all(a);
    return if size>1e-9f64 {[v(a,0)/size,v(a,1)/size,v(a,2)/size]} else {[0f64,1f64,0f64]};
}
pub fn arc(a:List<f64>,height:f64)->List<f64> {
    let axis=norm(a);
    return [v(axis,0)*height,v(axis,1)*height,v(axis,2)*height];
}
record Frame {a:List<f64>,b:List<f64>,}
pub fn basis(axis:List<f64>)->Frame {
    let dir=norm(axis);
    let guide=if m.abs(v(dir,1))<0.9f64 {[0f64,1f64,0f64]} else {[1f64,0f64,0f64]};
    let a=norm(r.cross(guide,dir));
    return Frame{a:a,b:r.cross(dir,a)};
}
pub fn vortex(f:Frame,progress:f64,seed:f64,turns:f64,radius:f64)->List<f64> {
    let pi=3.141592653589793f64;
    let theta=progress*turns*pi*2f64+seed*pi*2f64;
    let c=m.cos(theta);let s=m.sin(theta);
    var row:Buffer<f64>=Buffer.empty();
    for k in 0..3 {row=row.push((v(f.a,k)*c+v(f.b,k)*s)*radius);}
    return row.freeze();
}
