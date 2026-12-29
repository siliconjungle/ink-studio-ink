module Studio.ShadeBrdf;

import "rig.ink" as r;
import "geometry_math.ink" as geom;
import "js_math.ink" as math;
import "shade_pbr.ink" as pbr;

record Basis {n:r.Point,v:r.Point,t:r.Point,b:r.Point,nv:f64,}
record Surface {
    base:r.Point,rough:f64,metal:f64,coat:f64,coatRough:f64,emission:r.Point,
}
record Lobe {f0:r.Point,axes:r.Point,coat:f64,}
record Half {h:r.Point,fresnel:r.Point,coat:f64,}

fn gray(x:f64)->r.Point {return r.point(x,x,x);}
fn product(a:r.Point,b:r.Point)->r.Point {return r.point(a.x*b.x,a.y*b.y,a.z*b.z);}
fn peak(a:r.Point)->f64 {return r.max(a.x,r.max(a.y,a.z));}
fn clamp(a:r.Point)->r.Point {return r.point(r.sat(a.x),r.sat(a.y),r.sat(a.z));}
fn cap(a:r.Point,value:f64)->r.Point {return r.point(r.min(value,a.x),r.min(value,a.y),r.min(value,a.z));}
fn frame(normal:r.Point,tangent:Option<r.Point>,view:r.Point)->Basis {
    let v=pbr.unit(view,r.point(0f64,0f64,1f64));
    let raw=pbr.unit(normal,v);
    let n=if r.dot(raw,v)<0f64 {r.scale(raw,-1f64)} else {raw};
    let stable=geom.perp(n);
    let t=tangent.fold(fn(a)=>pbr.unit(r.sub(a,r.scale(n,r.dot(a,n))),stable),fn(e)=>stable);
    return Basis{n:n,v:v,t:t,b:r.cross(n,t),nv:r.max(1e-4f64,r.dot(n,v))};
}
fn profile(surface:Surface,iorReflectance:f64,anisotropy:f64)->Lobe {
    let f0=geom.lerp(gray(iorReflectance),surface.base,surface.metal);
    let aspect=sqrt(1f64-0.9f64*anisotropy);
    let a=r.max(0.012f64,surface.rough*surface.rough);
    let ac=r.max(0.012f64,surface.coatRough*surface.coatRough);
    return Lobe{f0:f0,axes:r.point(a/aspect,a*aspect,ac),coat:surface.coat};
}
fn widen(lobe:Lobe,spread:f64)->Lobe {
    let delta=0.5f64*sqrt(spread);
    let a=lobe.axes;
    return Lobe{..lobe,axes:r.point(math.hypot(a.x,delta),math.hypot(a.y,delta),math.hypot(a.z,delta))};
}
fn schlick(cosine:f64)->f64 {return math.pow(1f64-r.sat(cosine),5f64);}
fn half(basis:Basis,light:r.Point,lobe:Lobe)->Half {
    let h=pbr.unit(r.add(basis.v,light),basis.n);
    let s=schlick(r.dot(basis.v,h));
    return Half{h:h,fresnel:geom.lerp(lobe.f0,gray(1f64),s),coat:lobe.coat*r.mix(0.04f64,1f64,s)};
}
fn projected(basis:Basis,w:r.Point,nw:f64,ax:f64,ay:f64)->f64 {
    return geom.len(r.point(r.dot(basis.t,w)*ax,r.dot(basis.b,w)*ay,nw));
}
fn pi()->f64 {return 3.141592653589793f64;}
fn distribution(h:r.Point,light:r.Point,basis:Basis,nl:f64,ax:f64,ay:f64)->f64 {
    let nh=r.max(0f64,r.dot(basis.n,h));
    let x=r.dot(basis.t,h)/ax;
    let y=r.dot(basis.b,h)/ay;
    let denominator=x*x+y*y+nh*nh;
    let d=1f64/(pi()*ax*ay*denominator*denominator);
    let view=projected(basis,basis.v,basis.nv,ax,ay);
    let lamp=projected(basis,light,nl,ax,ay);
    return 0.5f64*d/r.max(1e-6f64,nl*view+basis.nv*lamp);
}
fn shine(light:r.Point,basis:Basis,nl:f64,angles:Half,axes:r.Point)->r.Point {
    let base=distribution(angles.h,light,basis,nl,axes.x,axes.y);
    let top=if angles.coat>0f64 {angles.coat*distribution(angles.h,light,basis,nl,axes.z,axes.z)} else {0f64};
    let smooth=r.scale(r.scale(angles.fresnel,base),1f64-angles.coat);
    return r.add(smooth,gray(top));
}
fn lambert(surface:Surface,angles:Half)->r.Point {
    let pigment=r.scale(surface.base,1f64-surface.metal);
    let diffuse=geom.divide(product(pigment,r.sub(gray(1f64),angles.fresnel)),pi());
    return r.scale(diffuse,1f64-angles.coat);
}
fn environmentAt(env:pbr.Environment,y:f64)->r.Point {
    return geom.lerp(env.horizon,if y>=0f64 {env.sky} else {env.ground},math.abs(y));
}
fn indirect(env:pbr.Environment,surface:Surface,basis:Basis,lobe:Lobe)->r.Point {
    let diffuseEnv=environmentAt(env,basis.n.y);
    let reflectedY=(2f64*basis.nv*basis.n.y-basis.v.y)*(1f64-surface.rough*surface.rough);
    let reflectionEnv=environmentAt(env,reflectedY);
    let grazing=schlick(basis.nv);
    let coatView=surface.coat*r.mix(0.04f64,1f64,grazing);
    let fresnel=geom.lerp(lobe.f0,gray(1f64),grazing);
    let pigment=r.scale(surface.base,1f64-surface.metal);
    let diffuse=product(product(pigment,r.sub(gray(1f64),fresnel)),diffuseEnv);
    let reflected=r.scale(product(fresnel,reflectionEnv),1f64-0.5f64*surface.rough);
    let lit=r.add(r.scale(r.add(diffuse,reflected),1f64-coatView),r.scale(reflectionEnv,coatView));
    return r.add(surface.emission,r.scale(lit,env.intensity));
}
