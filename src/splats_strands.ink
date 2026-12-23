module StudioStrandGeometry;
import "rig.ink" as r;
import "js_number.ink" as n;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

pub fn tag(section:f64,hard:Bool,beta:Bool,group:f64)->f64 {
    if hard {return -(1048576f64+group*4f64+section);}
    return -161291.375f64-section-(if beta {3f64} else {0f64});
}
pub fn section(value:f64,group:f64)->f64 {
    let code=-161291.375f64-value;
    if code>=0f64&&code<=5f64&&floor(code)==code {return if code>=3f64 {code-3f64} else {code};}
    if group>0f64 {return -value-1048576f64-group*4f64;}
    return -1f64;
}
pub fn isRow(section:f64,flags:f64,radius:f64,half:f64)->Bool {
    return section>=0f64&&(n.uint32(flags)&15)==0&&radius>0f64&&half>0f64;
}
pub fn emission(a:f64,b:f64,c:f64)->Bool {return n.truthy(a)||n.truthy(b)||n.truthy(c);}
pub fn shift(p:r.Point,d:r.Point,k:f64)->r.Point {return m.mad(p,d,k);}
pub fn budget(v:f64)->Bool {return v>0f64&&v<=4f64;}
pub fn distance(a:r.Point,b:r.Point)->f64 {return m.dist(a,b);}
pub fn mix(a:r.Point,b:r.Point,t:f64)->r.Point {return m.lerp(a,b,t);}
pub fn viewOffset(a:r.Point,b:r.Point,c:r.Point,d:r.Point,bias:f64)->f64 {
    return -r.dot(a,b)-bias-r.dot(c,d);
}
fn term(i:f64,j:f64,x:f64,y:f64,u:f64,v:f64,along:f64,variance:f64,minor:f64)->f64 {
    return along*i*j+variance*x*y+minor*u*v;
}
pub fn tensor(axis:r.Point,major:r.Point,normal:r.Point,along:f64,variance:f64,minor:f64)->List<f64> {
    return [
        term(axis.x,axis.x,major.x,major.x,normal.x,normal.x,along,variance,minor),
        term(axis.x,axis.y,major.x,major.y,normal.x,normal.y,along,variance,minor),
        term(axis.x,axis.z,major.x,major.z,normal.x,normal.z,along,variance,minor),
        term(axis.y,axis.y,major.y,major.y,normal.y,normal.y,along,variance,minor),
        term(axis.y,axis.z,major.y,major.z,normal.y,normal.z,along,variance,minor),
        term(axis.z,axis.z,major.z,major.z,normal.z,normal.z,along,variance,minor)];
}
pub fn roundTensor(a:r.Point,half:f64,v:f64)->List<f64> {
    let s=half*half/3f64;
    return [v+s*a.x*a.x,s*a.x*a.y,s*a.x*a.z,v+s*a.y*a.y,s*a.y*a.z,v+s*a.z*a.z];
}
fn pivot(a:r.Matrix)->r.Point {
    if a.x.x>=a.y.y&&a.x.x>=a.z.z {return a.x;}
    return if a.y.y>=a.z.z {a.y} else {a.z};
}
fn unit(p:r.Point)->r.Point {
    let d=m.len(p);
    if d<=0f64 {return r.zero();}
    return r.point(p.x/d,p.y/d,p.z/d);
}
fn residual(p:r.Point,a:r.Point,b:f64,diagonal:r.Point,k:f64)->r.Point {
    return r.sub(r.sub(p,diagonal),r.scale(a,k*b));
}
record Shape {axis:r.Point,major:r.Point,minor:r.Point,radius:f64,half:f64,}
fn empty()->Shape {return Shape{axis:r.zero(),major:r.zero(),minor:r.zero(),radius:0f64,half:0f64};}
pub fn dimensions(c:r.Matrix,radius:f64,half:f64,scale:f64)->Shape {
    let ratio=(c.x.x+c.y.y+c.z.z)/(3f64*radius*radius+half*half/3f64);
    let v=ratio*radius*radius;
    let axis=if c.x.x>=c.y.y&&c.x.x>=c.z.z {r.point(c.x.x-v,c.x.y,c.x.z)}
      else {if c.y.y>=c.z.z {r.point(c.y.x,c.y.y-v,c.y.z)} else {r.point(c.z.x,c.z.y,c.z.z-v)}};
    let size=sqrt(ratio)*scale;
    if !(size>0f64) {return empty();}
    let a=if m.len(axis)>v*1e-7f64 {unit(axis)} else {r.point(1f64,0f64,0f64)};
    return Shape{..empty(),axis:a,radius:radius*size,half:half*size};
}
pub fn profile(c:r.Matrix,radius:f64,half:f64,aspect:f64,scale:f64,longitudinal:f64)->Shape {
    let ratio=aspect*aspect;
    let variance=(c.x.x+c.y.y+c.z.z)/(longitudinal+1f64+ratio);
    let size=sqrt(variance)*scale;
    if !(size>0f64)||aspect<0.1f64||aspect>=1f64 {return empty();}
    let matrix=r.Matrix{x:m.divide(c.x,variance),y:m.divide(c.y,variance),z:m.divide(c.z,variance)};
    var axis:r.Point=unit(pivot(matrix));
    if m.len(axis)==0f64 {return empty();}
    for i in 0..16 {axis=unit(r.apply(matrix,axis));}
    let k=longitudinal-ratio;
    let across=r.Matrix{
        x:residual(matrix.x,axis,axis.x,r.point(ratio,0f64,0f64),k),
        y:residual(matrix.y,axis,axis.y,r.point(0f64,ratio,0f64),k),
        z:residual(matrix.z,axis,axis.z,r.point(0f64,0f64,ratio),k)};
    let t=pivot(across);
    let major=unit(r.sub(t,r.scale(axis,r.dot(t,axis))));
    if m.len(major)==0f64 {return empty();}
    return Shape{axis:axis,major:major,minor:m.divide(r.cross(axis,major),aspect),radius:size,half:half*size/radius};
}
record Interval {first:f64,last:f64,age:f64,u:f64,}
pub fn interval(u:f64,end:f64,start:f64,stop:f64,trail:Bool,birth:f64,death:f64,time:f64,life:f64)->Interval {
    let length=end-u;
    var first:f64=r.max(0f64,(start-u)/length);
    var last:f64=r.min(1f64,(stop-u)/length);
    let duration=death-birth;
    let since=time-birth;
    if trail {
        if duration>0f64 {
            first=r.max(first,(since-life)/duration);
            last=r.min(last,since/duration);
        } else {if since<0f64||since>=life {last=first;}}
    }
    let age=r.max(0f64,since-duration*(first+last)/2f64);
    return Interval{first:first,last:last,age:age,u:r.min(1f64,age/life)};
}
pub fn specular(rough:f64,normal:r.Point,view:r.Point,light:r.Point,power:f64)->f64 {
    let facing=r.dot(normal,light);
    if facing<=0f64||r.dot(normal,view)>=0f64 {return 0f64;}
    let h=r.sub(light,view);
    if m.len(h)==0f64 {return 0f64;}
    let exponent=3f64+141f64*math.pow(1f64-rough,3f64);
    return math.pow(r.max(0f64,r.dot(normal,unit(h))),exponent)*facing*(0.62f64-0.36f64*rough)*power;
}
pub fn alpha(density:f64)->f64 {return -math.expm1(-density);}
pub fn tau(opacity:f64)->f64 {return -math.log1p(-r.min(0.999f64,opacity));}

fn sphere(center:r.Point,ray:r.Point,radius:f64,near:f64)->f64 {
    let at=r.dot(center,ray);
    let offset=r.sub(center,r.scale(ray,at));
    let disc=radius*radius-r.dot(offset,offset);
    if disc<0f64 {return math.infinity();}
    let reach=sqrt(disc);
    if at+reach<near {return math.infinity();}
    return r.max(near,at-reach);
}
record Cylinder { shift:f64,tilt:f64,a:f64,b:f64,c:f64, }
fn cylinder(p:r.Point,ray:r.Point,axis:r.Point,radius:f64)->Cylinder {
    let shift=r.dot(p,axis);
    let tilt=r.dot(ray,axis);
    let origin=r.sub(p,r.scale(axis,shift));
    let direction=r.sub(ray,r.scale(axis,tilt));
    return Cylinder{shift:shift,tilt:tilt,a:r.dot(direction,direction),b:r.dot(origin,direction),
        c:r.dot(origin,origin)-radius*radius};
}
pub fn radial(p:r.Point,ray:r.Point,axis:r.Point,radius:f64,near:f64)->f64 {
    let t=cylinder(p,ray,axis,radius);
    let disc=t.b*t.b-t.a*t.c;
    if t.a<1e-20f64||disc<0f64 {return math.infinity();}
    let reach=sqrt(disc);
    if (t.b+reach)/t.a<near {return math.infinity();}
    return r.max(near,(t.b-reach)/t.a);
}
fn capsule(p:r.Point,ray:r.Point,axis:r.Point,span:f64,radius:f64,near:f64)->f64 {
    let end=m.mad(p,axis,span);
    let first=r.min(sphere(p,ray,radius,near),sphere(end,ray,radius,near));
    if first==near {return near;}
    let q=cylinder(p,ray,axis,radius);
    let at=near*q.tilt-q.shift;
    if at>=0f64&&at<=span&&q.a*near*near-2f64*q.b*near+q.c<=0f64 {return near;}
    let disc=q.b*q.b-q.a*q.c;
    if q.a>1e-20f64&&disc>=0f64 {
        let t=(q.b-sqrt(disc))/q.a;
        let along=t*q.tilt-q.shift;
        if t>=near&&along>=0f64&&along<=span {return r.min(first,t);}
    }
    return first;
}
record RaySpan {start:f64,end:f64,}
fn slab(t:RaySpan,lo:f64,hi:f64,d:f64)->RaySpan {
    if m.abs(d)<1e-12f64 {
        if lo>0f64||hi<0f64 {return RaySpan{start:math.infinity(),end:-math.infinity()};}
        return t;
    }
    let a=lo/d;
    let b=hi/d;
    return RaySpan{start:r.max(t.start,r.min(a,b)),end:r.min(t.end,r.max(a,b))};
}
fn box(p:r.Point,ray:r.Point,half:f64,radius:f64,span:f64,near:f64)->f64 {
    let x=slab(RaySpan{start:near,end:math.infinity()},p.x,p.x+span,ray.x);
    let y=slab(x,p.y-half,p.y+half,ray.y);
    let z=slab(y,p.z-radius,p.z+radius,ray.z);
    if z.start>z.end {return math.infinity();}
    return z.start;
}
// A flat ribbon sweeps a rounded rectangle, the union of a box and four capsules.
pub fn entry(p:r.Point,ray:r.Point,axis:r.Point,radius:f64,span:f64,flat:Bool,near:f64)->f64 {
    if !flat {return capsule(p,ray,axis,span,radius,near);}
    let half=radius*0.75f64/0.25f64;
    let lower=r.point(p.x,p.y-half,p.z);
    let upper=r.point(p.x,p.y+half,p.z);
    let end=r.point(p.x+span,lower.y,p.z);
    let x=r.point(1f64,0f64,0f64);
    let y=r.point(0f64,1f64,0f64);
    let edges=r.min(capsule(lower,ray,x,span,radius,near),capsule(upper,ray,x,span,radius,near));
    let caps=r.min(capsule(lower,ray,y,2f64*half,radius,near),capsule(end,ray,y,2f64*half,radius,near));
    return r.min(box(p,ray,half,radius,span,near),r.min(edges,caps));
}
