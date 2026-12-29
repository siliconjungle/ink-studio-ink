module Studio.ShadeShadowMap;

import "rig.ink" as r;
import "geometry_math.ink" as geom;
import "js_math.ink" as math;
import "splats_frames.ink" as frames;
import "shade_pbr.ink" as pbr;
import "shade_depth.ink" as depth;

record Bounds {lo:r.Point,hi:r.Point,}
record Rect {x0:u32,y0:u32,x1:u32,y1:u32,}
record Caster {center:r.Point,a:f64,b:f64,c:f64,extent:f64,reach:f64,slopeU:f64,slopeV:f64,}
record Ellipse {a:f64,c:f64,det:f64,}
fn none()->Bounds {
    let inf=math.infinity();
    return Bounds{lo:r.point(inf,inf,inf),hi:r.point(-inf,-inf,-inf)};
}
fn union(a:Bounds,b:Bounds)->Bounds {
    let lo=r.point(r.min(a.lo.x,b.lo.x),r.min(a.lo.y,b.lo.y),r.min(a.lo.z,b.lo.z));
    let hi=r.point(r.max(a.hi.x,b.hi.x),r.max(a.hi.y,b.hi.y),r.max(a.hi.z,b.hi.z));
    return Bounds{lo:lo,hi:hi};
}
fn contains(bounds:Bounds)->Bool {return bounds.lo.x<=bounds.hi.x && bounds.lo.y<=bounds.hi.y;}
fn enclose(items:List<r.Point>)->Bounds {
    return foldl(items,none(),fn(p)=>fn(b)=>union(b,Bounds{lo:p,hi:p}));
}
fn axes(light:r.Point)->r.Matrix {
    let seed=if math.abs(light.y)>0.94f64 {r.identity().z} else {r.identity().y};
    let right=geom.unit(r.cross(seed,light));
    return r.axes(right,r.cross(light,right),light);
}
fn grid(sun:pbr.Light,basis:r.Matrix,b:Bounds)->depth.Grid {
    let guard=f64_from_u32(sun.filter)+2f64;
    let span=r.sub(b.hi,b.lo);
    let size=r.max(1e-6f64,r.max(span.x,span.y))/(f64_from_u32(sun.mapSize)-2f64*guard-1f64);
    let w=geom.unsigned(ceil(span.x/size)+2f64*guard);
    let h=geom.unsigned(ceil(span.y/size)+2f64*guard);
    return depth.Grid{axes:basis,minU:b.lo.x-guard*size,minV:b.lo.y-guard*size,width:w,height:h,
        texel:size,bias:sun.bias+size*0.25f64,filter:sun.filter};
}
fn start(value:f64,origin:f64,texel:f64)->u32 {return geom.unsigned(r.max(0f64,ceil((value-origin)/texel-0.5f64)));}
fn stop(value:f64,origin:f64,texel:f64,size:u32)->u32 {
    return geom.unsigned(r.min(f64_from_u32(size),floor((value-origin)/texel-0.5f64)+1f64));
}
// All bounds are inclusive at pixel centers. Integer maxima in a Rect
// are exclusive so an empty projected region stays empty.
fn bounds(g:depth.Grid,b:Bounds)->Rect {
    return Rect{x0:start(b.lo.x,g.minU,g.texel),y0:start(b.lo.y,g.minV,g.texel),
        x1:stop(b.hi.x,g.minU,g.texel,g.width),y1:stop(b.hi.y,g.minV,g.texel,g.height)};
}
fn center(origin:f64,i:u32,texel:f64)->f64 {return origin+(f64_from_u32(i)+0.5f64)*texel;}
fn origin(g:depth.Grid,u:f64,v:f64,z:f64)->r.Point {
    return r.add(r.add(r.scale(g.axes.x,u),r.scale(g.axes.y,v)),r.scale(g.axes.z,z));
}
fn source(c:r.Matrix)->r.Matrix {
    return frames.symmetric(c.x,r.point(c.y.y,c.y.z,c.z.z));
}
fn project(frame:frames.Frame,basis:r.Matrix)->Option<Caster> {
    let position=frame.position;
    if position.y< -30f64 || !(frame.opacity>=1f64) || !is_finite(frame.opacity) {return None;}
    let at=r.apply(basis,position);
    let covariance=source(frame.covariance);
    let a=r.dot(basis.x,r.apply(covariance,basis.x));
    let b=r.dot(basis.x,r.apply(covariance,basis.y));
    let c=r.dot(basis.y,r.apply(covariance,basis.y));
    if !pbr.finite(at) || !is_finite(a) || !is_finite(b) || !is_finite(c) || a<0f64 || c<0f64 {return None;}
    let extent=2f64*math.log(frame.opacity/0.5f64);
    let reach=2f64*sqrt(r.max(0f64,r.dot(basis.z,r.apply(covariance,basis.z))));
    let n=frame.normal.fold(fn(v)=>v,fn(e)=>r.zero());
    let facing=r.dot(n,basis.z);
    let slopeU=if math.abs(facing)>=0.09f64 {-r.dot(n,basis.x)/facing} else {0f64};
    let slopeV=if math.abs(facing)>=0.09f64 {-r.dot(n,basis.y)/facing} else {0f64};
    return Some(Caster{center:at,a:a,b:b,c:c,extent:extent,reach:reach,slopeU:slopeU,slopeV:slopeV});
}
fn ellipse(c:Caster,minimum:f64)->Bounds {
    let extent=r.point(sqrt((c.a+minimum)*c.extent),sqrt((c.c+minimum)*c.extent),0f64);
    return Bounds{lo:r.sub(c.center,extent),hi:r.add(c.center,extent)};
}
fn opaque(before:Buffer<f32>,at:u32,z:f64)->Buffer<f32> {
    let previous=f64_from_f32(before.at_or(at,depth.empty()));
    if z<=previous {return before;}
    return before.set(at,f32_from_f64(z));
}
fn covered(c:Caster,e:Ellipse,du:f64,dv:f64)->Bool {
    return (e.c*du*du-2f64*c.b*du*dv+e.a*dv*dv)/e.det<=c.extent;
}
fn surface(c:Caster,du:f64,dv:f64)->f64 {
    let offset=r.max(-c.reach,r.min(c.reach,c.slopeU*du+c.slopeV*dv));
    return c.center.z+offset;
}
fn disk(before:Buffer<f32>,g:depth.Grid,c:Caster)->Buffer<f32> {
    let minimum=0.15f64*(g.texel*g.texel);
    let a=c.a+minimum;
    let vertical=c.c+minimum;
    let determinant=a*vertical-c.b*c.b;
    if !(determinant>0f64) {return before;}
    let e=Ellipse{a:a,c:vertical,det:determinant};
    let rect=bounds(g,ellipse(c,minimum));
    var map:Buffer<f32>=before;
    var y:u32=rect.y0;
    while y<rect.y1 limit 1024 {
        let dv=center(g.minV,y,g.texel)-c.center.y;
        var x:u32=rect.x0;
        while x<rect.x1 limit 1024 {
            let du=center(g.minU,x,g.texel)-c.center.x;
            if covered(c,e,du,dv) {map=opaque(map,y*g.width+x,surface(c,du,dv));}
            x=x+1;
        }
        y=y+1;
    }
    return map;
}
fn raster(g:depth.Grid,casters:List<Caster>)->Buffer<f32> {
    var map:Buffer<f32>=buffer_fill(g.width*g.height,depth.empty());
    for c in casters {map=disk(map,g,c);}
    return map;
}
