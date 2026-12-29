module Studio.ShadeShadowShell;

import "rig.ink" as r;
import "geometry_math.ink" as geom;
import "geometry_profile.ink" as ranges;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "shade_shadow_map.ink" as project;
import "shade_shadow_mesh.ink" as mesh;
import "shade_depth.ink" as depth;

// Each painted texel carries a closed depth interval. The low 12 bits
// hold the front, the next 12 hold the back, matching the three bytes
// of the reference shadow shell.
record Shell {width:u32,height:u32,min:f64,max:f64,data:List<u32>,}
record Plane {
    origin:r.Point,normal:r.Point,u:r.Point,v:r.Point,image:mesh.Image,mapping:mesh.Mapping,
    cutoff:f64,shell:Option<Shell>,shellScale:f64,
}
fn size(w:u32,h:u32)->Bool {return w>=1 && w<=1024 && h>=1 && h<=1024;}
fn quantize(x:f64,lo:f64,span:f64)->u32 {
    return if span==0f64 {0} else {geom.unsigned(number.round((x-lo)/span*4095f64))};
}
fn value(items:List<f64>,i:u32)->f64 {return items.at_or(if length(items)==1 {0} else {i},0f64);}
fn valid(items:List<f64>,n:u32)->Bool {return length(items)==1 || length(items)==n;}
fn key(front:f64,back:f64,lo:f64,span:f64)->u32 {
    return quantize(front,lo,span) | wrapping_shl(quantize(back,lo,span),12);
}
fn shell(width:u32,height:u32,front:List<f64>,back:List<f64>)->Result<Option<Shell>,String> {
    if !size(width,height) {return Err("Shadow shells need between 1 and 1024 pixels on each axis");}
    let n=width*height;
    if !valid(front,n) || !valid(back,n) {return Err("A shadow shell needs a depth or one per paint texel");}
    var lo:f64=math.infinity();
    var hi:f64= -math.infinity();
    var bad:Bool=false;
    let indices=ranges.indices(n);
    for i in indices {
        let f=value(front,i);
        let b=value(back,i);
        bad=bad || !(b>= -64f64 && f<=64f64 && b<=f);
        lo=r.min(lo,b);
        hi=r.max(hi,f);
    }
    if bad {return Err("Shadow shell depths must be finite, in [-64, 64], with back at or behind front");}
    if lo==0f64 && hi==0f64 {return Ok(None);}
    let codes=indices.map(fn(i)=>key(value(front,i),value(back,i),lo,hi-lo));
    return Ok(Some(Shell{width:width,height:height,min:lo,max:hi,data:codes}));
}
fn index(x:u32,original:u32,size0:u32)->u32 {
    return geom.unsigned(floor((f64_from_u32(x)+0.5f64)*f64_from_u32(original)/f64_from_u32(size0)));
}
fn fit(q:Shell,w:u32,h:u32)->Shell {
    if q.width==w && q.height==h {return q;}
    let pixels=ranges.indices(w*h).map(fn(i)=>q.data.at_or(
        index(quot_or(i,w,0),q.height,h)*q.width+index(rem_or(i,w,0),q.width,w),0));
    return Shell{..q,width:w,height:h,data:pixels};
}
fn crop(q:Shell,b:mesh.Region)->Shell {
    let w=b.width;
    let pixels=ranges.indices(w*b.height).map(fn(i)=>q.data.at_or(
        (b.y+quot_or(i,w,0))*q.width+b.x+rem_or(i,w,0),0));
    return Shell{..q,width:w,height:b.height,data:pixels};
}

record Span {lo:f64,hi:f64,}
fn slab(span:Span,start:f64,speed:f64,lo:f64,hi:f64)->Span {
    if math.abs(speed)<=1e-8f64 {
        return if start>=lo && start<=hi {span} else {Span{lo:1f64,hi:0f64}};
    }
    let a=(lo-start)/speed;
    let b=(hi-start)/speed;
    return Span{lo:r.max(span.lo,r.min(a,b)),hi:r.min(span.hi,r.max(a,b))};
}
record Axis {base:f64,delta:f64,sign:f64,count:u32,}
fn axis(origin:f64,direction:f64,offset:f64,scale:f64,count:u32)->Axis {
    let delta=direction*scale;
    let step=if math.abs(delta)<=1e-8f64 {0f64} else {math.sign(delta)};
    return Axis{base:offset+origin*scale,delta:delta,sign:step,count:count};
}
fn begin(a:Axis,time:f64)->f64 {
    let start=a.base+a.delta*time;
    let i=if a.sign<0f64 {ceil(start)-1f64} else {floor(start)};
    return f64_from_u32(mesh.clamped(i,a.count));
}
fn next(a:Axis,i:f64)->f64 {
    if a.sign>0f64 && i+1f64<f64_from_u32(a.count) {return (i+1f64-a.base)/a.delta;}
    if a.sign<0f64 && i>0f64 {return (i-a.base)/a.delta;}
    return math.infinity();
}
record Ray {origin:r.Point,direction:r.Point,stop:f64,}
record Walk {x:Axis,y:Axis,base:f64,decode:f64,ray:Ray,}
fn interval(q:Walk,span:Span,key0:u32)->f64 {
    let back=q.base+f64_from_u32(wrapping_shr(key0,12))*q.decode;
    let front=q.base+f64_from_u32(key0 & 4095)*q.decode;
    let hit=slab(span,q.ray.origin.z,q.ray.direction.z,back,front);
    return if hit.lo<=hit.hi && hit.lo<q.ray.stop {hit.lo} else {math.infinity()};
}
fn visit(p:Plane,s:Shell,q:Walk,span:Span)->f64 {
    var time:f64=span.lo;
    var x:f64=begin(q.x,time);
    var y:f64=begin(q.y,time);
    var found:f64=math.infinity();
    var done:Bool=false;
    var i:u32=0;
    // Cross at least one cell boundary per step, including both axes at
    // an exact corner. The initial cell accounts for the extra iteration.
    while !done && i<p.image.width+p.image.height+1 limit 2049 {
        let nx=next(q.x,x);
        let ny=next(q.y,y);
        let far=r.min(span.hi,r.min(nx,ny));
        let at=geom.unsigned(y)*p.image.width+geom.unsigned(x);
        if far>=time && f64_from_u32(p.image.alpha.at_or(at,0))>=p.cutoff {
            found=interval(q,Span{lo:time,hi:far},s.data.at_or(at,0));
        }
        done=is_finite(found) || far>=span.hi;
        if nx<=ny {x=x+q.x.sign;}
        if ny<=nx {y=y+q.y.sign;}
        time=r.max(time,far);
        i=i+1;
    }
    return found;
}
fn trace(p:Plane,s:Shell,q:Ray)->f64 {
    let near=1e-5f64;
    if q.stop<=near {return math.infinity();}
    let u=slab(Span{lo:near,hi:q.stop},q.origin.x,q.direction.x,0f64,1f64);
    let v=slab(u,q.origin.y,q.direction.y,0f64,1f64);
    let low=s.min*p.shellScale;
    let high=s.max*p.shellScale;
    let span=slab(v,q.origin.z,q.direction.z,low,high);
    if span.lo>span.hi || span.lo>=q.stop {return math.infinity();}
    let x=axis(q.origin.x,q.direction.x,p.mapping.x,p.mapping.width,p.image.width);
    let y=axis(q.origin.y,q.direction.y,p.mapping.y,p.mapping.height,p.image.height);
    let walk=Walk{x:x,y:y,base:low,decode:(high-low)/4095f64,ray:q};
    return visit(p,s,walk,span);
}
fn distance(p:Plane,s:Shell,origin:r.Point,direction:r.Point,stop:f64)->f64 {
    let relative=r.sub(p.origin,origin);
    let start=r.point(-r.dot(relative,p.u),-r.dot(relative,p.v),r.dot(relative,p.normal));
    let delta=r.point(r.dot(direction,p.u),r.dot(direction,p.v),-r.dot(direction,p.normal));
    return trace(p,s,Ray{origin:start,direction:delta,stop:stop});
}
record Caster {plane:Plane,shell:Shell,points:List<r.Point>,}
record Projected {caster:Caster,box:project.Bounds,}
fn projectShell(c:Caster,axes:r.Matrix)->Projected {
    return Projected{caster:c,box:project.enclose(c.points.map(fn(p)=>r.apply(axes,p)))};
}
fn raster(before:Buffer<f32>,grid:depth.Grid,item:Projected)->Buffer<f32> {
    let rect=project.bounds(grid,item.box);
    let front=item.box.hi.z+grid.texel;
    let stop=front-item.box.lo.z+grid.texel;
    let direction=r.scale(grid.axes.z,-1f64);
    var map:Buffer<f32>=before;
    var y:u32=rect.y0;
    while y<rect.y1 limit 1024 {
        let v=project.center(grid.minV,y,grid.texel);
        var x:u32=rect.x0;
        while x<rect.x1 limit 1024 {
            let u=project.center(grid.minU,x,grid.texel);
            let origin=project.origin(grid,u,v,front);
            let z=distance(item.caster.plane,item.caster.shell,origin,direction,stop);
            map=project.opaque(map,y*grid.width+x,front-z);
            x=x+1;
        }
        y=y+1;
    }
    return map;
}
