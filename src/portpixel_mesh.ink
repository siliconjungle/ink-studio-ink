module StudioPortPixelMesh;
import "js_math.ink" as m;
import "rig.ink" as r;

record Bounds { lo:f64,hi:f64, }
record Face { a:r.Point,u:r.Point,v:r.Point,det:f64,x:Bounds,y:Bounds,work:f64, }
fn interval(a:f64,b:f64,c:f64,w:f64)->Bounds {
    let lo=m.min(a,m.min(b,c));
    let hi=m.max(a,m.max(b,c));
    return Bounds{lo:m.max(0f64,ceil(lo-0.5f64)),hi:m.min(w-1f64,floor(hi-0.5f64))};
}
fn project(p:r.Point,w:f64,h:f64)->r.Point { return r.point(p.x*w,p.y*h,0f64); }
fn area(a:r.Point,b:r.Point)->f64 { return a.x*b.y-a.y*b.x; }
pub fn face(first:r.Point,second:r.Point,third:r.Point,w:f64,h:f64)->Face {
    let a=project(first,w,h);
    let b=project(second,w,h);
    let c=project(third,w,h);
    let u=r.sub(b,a);
    let v=r.sub(c,a);
    let det=area(u,v);
    let x=interval(a.x,b.x,c.x,w);
    let y=interval(a.y,b.y,c.y,h);
    let work=if m.abs(det)<1e-9f64 { 0f64 } else { m.max(0f64,x.hi-x.lo+1f64)*m.max(0f64,y.hi-y.lo+1f64) };
    return Face{a:a,u:u,v:v,det:det,x:x,y:y,work:work};
}
pub fn sample(f:Face,x:f64,y:f64,a:r.Point,b:r.Point,c:r.Point)->r.Point {
    let d=r.point(x+0.5f64-f.a.x,y+0.5f64-f.a.y,0f64);
    let s=area(d,f.v)/f.det;
    let t=area(f.u,d)/f.det;
    let w=1f64-s-t;
    if s< -1e-8f64 || t< -1e-8f64 || w< -1e-8f64 { return r.zero(); }
    return r.point(a.x*w+b.x*s+c.x*t,a.y*w+b.y*s+c.y*t,1f64);
}
pub fn mix(a:f64,b:f64,t:f64)->f64 { return a*(1f64-t)+b*t; }
