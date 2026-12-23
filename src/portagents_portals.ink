module StudioDoorways;
import "rig.ink" as r;
import "geometry_math.ink" as v;
import "js_math.ink" as m;

record Basis {normal:r.Point,right:r.Point,up:r.Point,valid:Bool,}
record Frame {origin:r.Point,basis:Basis,}
record Mask {width:u32,height:u32,data:List<u32>,}
record Aperture {w:f64,h:f64,ellipse:Bool,}
record Hit {valid:Bool,fraction:f64,point:r.Point,}
pub fn anchor(normal:r.Point,up:r.Point)->Basis {
    let n=v.norm(normal,r.zero());
    let right=v.norm(r.cross(up,n),r.zero());
    return Basis{normal:n,right:right,up:r.cross(n,right),valid: !(v.len(n)<0.99f64||v.len(right)<0.99f64)};
}
pub fn channel(channels:f64)->String {
    if channels==2f64||channels==4f64 {return "alpha";}
    return if channels==1f64 {"zero"} else {"luma"};
}
pub fn paint(data:List<f64>,threshold:f64)->List<u32> {
    return data.map(fn(x)=>if x>0f64&&x>=threshold-1e-12f64 {255} else {0});
}
pub fn direction(a:Basis,b:Basis,value:r.Point)->r.Point {
    let x=r.dot(value,a.right);
    let y=r.dot(value,a.up);
    let z=r.dot(value,a.normal);
    return v.mad(v.mad(r.scale(b.right,-x),b.up,y),b.normal,-z);
}
pub fn point(a:Frame,b:Frame,value:r.Point)->r.Point {
    return r.add(b.origin,direction(a.basis,b.basis,r.sub(value,a.origin)));
}
fn coord(value:f64,spacing:f64,n:u32)->u32 {
    return u32_from_f64(v.clamp(floor(value/spacing),0f64,f64_from_u32(n-1))).fold(fn(i)=>i,fn(u)=>0);
}
fn distance(value:f64,spacing:f64,i:u32)->f64 {
    return m.max(m.max(f64_from_u32(i)*spacing-value,value-f64_from_u32(i+1)*spacing),0f64);
}
fn cells(value:f64,spacing:f64,n:u32,radius:f64)->List<u32> {
    let start=coord(value-radius,spacing,n);
    let end=coord(value+radius,spacing,n);
    return buffer_fill(end-start+1,0).freeze().map_indexed(fn(i)=>fn(x)=>i+start);
}
fn cleared(mask:Mask,x:f64,y:f64,door:Aperture,radius:f64)->Bool {
    if mask.width==0 {return true;}
    let dx=2f64*door.w/f64_from_u32(mask.width);
    let dy=2f64*door.h/f64_from_u32(mask.height);
    let px=x+door.w;
    let py=door.h-y;
    if mask.data.at_or(coord(py,dy,mask.height)*mask.width+coord(px,dx,mask.width),0)==0 {return false;}
    if radius==0f64 {return true;}
    let columns=cells(px,dx,mask.width,radius);
    var ok:Bool=true;
    for j in cells(py,dy,mask.height,radius) {
        let dv=distance(py,dy,j);
        for i in columns {
            if mask.data.at_or(j*mask.width+i,0)==0 {
                let du=distance(px,dx,i);
                if du*du+dv*dv<radius*radius {ok=false;}
            }
        }
    }
    return ok;
}
fn fits(door:Aperture,x:f64,y:f64,radius:f64)->Bool {
    if door.ellipse {return m.hypot(x/door.w,y/door.h)+radius/m.min(door.w,door.h)<=1f64;}
    return m.abs(x)+radius<=door.w&&m.abs(y)+radius<=door.h;
}
pub fn hit(a:Frame,door:Aperture,mask:Mask,previous:r.Point,next:r.Point,radius:f64)->Hit {
    let p=r.sub(previous,a.origin);
    let q=r.sub(next,a.origin);
    let z0=r.dot(p,a.basis.normal);
    let z1=r.dot(q,a.basis.normal);
    if z0<0f64||z1>=0f64||radius>=m.min(door.w,door.h) {
        return Hit{valid:false,fraction:0f64,point:r.zero()};
    }
    let fraction=z0/(z0-z1);
    let at=v.mad(p,r.sub(q,p),fraction);
    let x=r.dot(at,a.basis.right);
    let y=r.dot(at,a.basis.up);
    let valid=fits(door,x,y,radius)&&cleared(mask,x,y,door,radius);
    return Hit{valid:valid,fraction:fraction,point:r.add(a.origin,at)};
}
