module StudioGeometryCurve;

import "rig.ink" as r;
import "portcurve_core.ink" as core;
import "js_math.ink" as math;
import "geometry_math.ink" as g;

// kp-curve.js. Distance along a polyline is independent of the density of
// its authored control points. Build the stations once for repeated queries.
record Path { points:List<r.Point>, stations:List<f64>, distance:f64, }
record Frame { p:r.Point, tangent:r.Point, normal:r.Point, binormal:r.Point, t:f64, }

fn intervals(n:u32,default_n:u32)->u32 {return if n==0 {default_n} else {n};}
fn steps(n:u32)->List<u32> {
    let a:Buffer<u32>=buffer_fill(n,0);
    return a.freeze().map_indexed(fn(i)=>fn(v)=>i);
}
fn fraction(i:u32,n:u32)->f64 {return f64_from_u32(i)/f64_from_u32(n);}
// KIT.curve.length and V.dist use the same scaled three-component
// hypot. Avoid a dynamic list per edge on the ordinary finite path.
fn delta(a:r.Point,b:r.Point)->f64 {
    let v=r.sub(a,b);
    if is_finite(v.x) && is_finite(v.y) && is_finite(v.z) {return g.len(v);}
    return math.hypot_all([v.x,v.y,v.z]);
}
fn xaxis()->r.Point {return r.point(1f64,0f64,0f64);}
fn yaxis()->r.Point {return r.point(0f64,1f64,0f64);}
fn zaxis()->r.Point {return r.point(0f64,0f64,1f64);}

pub fn path(pts:List<r.Point>)->Path {
    var total:f64=0f64;
    var prev:r.Point=pts.at_or(0,r.zero());
    var stations:Buffer<f64>=Buffer.empty();
    for p in pts {
        if stations.len()!=0 {total=total+delta(p,prev);}
        stations=stations.push(total);
        prev=p;
    }
    return Path{points:pts,stations:stations.freeze(),distance:total};
}
pub fn arcLength(pts:List<r.Point>)->f64 {
    var total:f64=0f64;
    var prev:r.Point=r.zero();
    var first:Bool=true;
    for p in pts {
        if !first {total=total+delta(p,prev);}
        prev=p;
        first=false;
    }
    return total;
}
pub fn sample(route:Path,t:f64)->r.Point {
    let n=length(route.points);
    let first=route.points.at_or(0,r.zero());
    if n<2 {return first;}
    let target=r.sat(t)*route.distance;
    var lo:u32=1;
    var hi:u32=n-1;
    while lo<hi limit 32 {
        let mid=lo+quot_or(hi-lo,2,0);
        if route.stations.at_or(mid,0f64)>=target {hi=mid;} else {lo=mid+1;}
    }
    let a=route.points.at_or(lo-1,first);
    let b=route.points.at_or(lo,first);
    let span=delta(a,b);
    let portion=if span>0f64 {r.min(1f64,(target-route.stations.at_or(lo-1,0f64))/span)} else {0f64};
    return g.lerp(a,b,portion);
}
pub fn at(pts:List<r.Point>,t:f64)->r.Point {return sample(path(pts),t);}
// Retain the stations when sampling different densities of the same
// path. The checked API reports a missing first point instead of
// attempting the source's pts[0].slice() on an empty curve.
pub fn sampleSection(route:Path,a:f64,b:f64,n:u32)->Result<List<r.Point>,String> {
    if length(route.points)==0 {return Err("A curve needs at least one point");}
    // C.resample includes i=0 even for zero intervals. JS 0/0 selects
    // the final edge in C.at, which may itself have zero length.
    if n==0 {return Ok([sample(route,math.nan())]);}
    let start:Buffer<r.Point>=Buffer.empty();
    let out=repeat_until(n+1,start,fn(buf)=>false,
        fn(i)=>fn(buf)=>buf.push(sample(route,a+(b-a)*f64_from_u32(i)/f64_from_u32(n))));
    return Ok(out.freeze());
}
fn section(pts:List<r.Point>,a:f64,b:f64,n:u32)->List<r.Point> {
    return sampleSection(path(pts),a,b,n).fold(fn(v)=>v,fn(e)=>[]);
}
pub fn resample(pts:List<r.Point>,n:u32)->List<r.Point> {
    return section(pts,0f64,1f64,n);
}
pub fn trim(pts:List<r.Point>,a:f64,b:f64)->List<r.Point> {
    let extent=f64_from_u32(length(pts))*math.abs(b-a);
    let n=r.max(2f64,ceil(extent));
    return section(pts,a,b,g.unsigned(n));
}

fn direction(pts:List<r.Point>,p:r.Point,i:u32,closed:Bool)->r.Point {
    let end=length(pts)-1;
    let next=pts.at_or(i+1,p);
    let prev=pts.at_or(if i>0 {i-1} else {0},p);
    if closed && end>0 && (i==0 || i==end) {
        return core.tangent(pts.at_or(end-1,p),pts.at_or(1,p),prev,p,next);
    }
    return core.tangent(prev,next,prev,p,next);
}
fn frame(p:r.Point,t:r.Point,n:r.Point,d:f64)->Frame {
    return Frame{p:p,tangent:t,normal:n,binormal:r.cross(t,n),t:d};
}
fn closeLoop(items:List<Frame>,first:Frame,last:Frame)->List<Frame> {
    // Distribute residual twist by distance, including uneven or repeated samples.
    let a=math.atan2(r.dot(first.tangent,r.cross(last.normal,first.normal)),r.dot(last.normal,first.normal));
    var out:Buffer<Frame>=Buffer.empty();
    var i:u32=0;
    for q in items {
        if i+1==length(items) {
            let seam=core.closeNormal(first.tangent,first.normal,0f64);
            out=out.push(frame(q.p,first.tangent,seam,q.t));
        } else {
            let angle=a*q.t;
            let normal=core.closeNormal(q.tangent,q.normal,angle);
            out=out.push(frame(q.p,q.tangent,normal,q.t));
        }
        i=i+1;
    }
    return out.freeze();
}
pub fn transport(pts:List<r.Point>,up:r.Point,closed:Bool)->List<Frame> {
    if length(pts)==0 {return [];}
    let route=path(pts);
    let p0=pts.at_or(0,r.zero());
    var lastT:r.Point=direction(pts,p0,0,closed);
    var normal:r.Point=core.initial(up,lastT);
    let start=frame(p0,lastT,normal,0f64);
    var out:Buffer<Frame>=Buffer.empty();
    var i:u32=0;
    for p in pts {
        let t=direction(pts,p,i,closed);
        if i>0 {normal=core.transport(lastT,t,normal);}
        let d=if route.distance>0f64 {route.stations.at_or(i,0f64)/route.distance} else {0f64};
        out=out.push(frame(p,t,normal,d));
        lastT=t;
        i=i+1;
    }
    let items=out.freeze();
    if closed && route.distance>0f64 {return closeLoop(items,start,items.at_or(i-1,start));}
    return items;
}
pub fn frames(pts:List<r.Point>,up:r.Point)->List<Frame> {
    let n=length(pts);
    let closed=n>3 && delta(pts.at_or(0,r.zero()),pts.at_or(n-1,r.zero()))<0.00000001f64;
    return transport(pts,up,closed);
}
pub fn noise(pts:List<r.Point>,amp:f64,freq:f64,seed:f64)->List<r.Point> {
    let s=(if seed==0f64 {1f64} else {seed})*1.731f64;
    let wave=arcLength(pts)*(if freq==0f64 {2f64} else {freq});
    var out:Buffer<r.Point>=Buffer.empty();
    for f in frames(pts,yaxis()) {
        let x=f.t*wave;
        let u=math.sin(x+s)*math.sin(x*0.61f64+s*2.3f64);
        let v=math.sin(x*0.83f64+s*3.7f64)*math.sin(x*1.37f64+s);
        let amount=amp*math.sin(3.141592653589793f64*f.t);
        out=out.push(r.add(f.p,r.scale(r.add(r.scale(f.normal,u),r.scale(f.binormal,v)),amount)));
    }
    return out.freeze();
}

// The form sculptor sweeps about local Y, carrying the projected X guide
// between stations. Its fallback differs from minimum-rotation frames.
pub fn axes(axis:r.Point,guide:r.Point)->r.Matrix {
    let y=if r.magnitude(axis)<0.0000001f64 {yaxis()} else {r.unit(axis)};
    let z0=r.cross(guide,y);
    let alt=if math.abs(y.x)<0.87f64 {xaxis()} else {zaxis()};
    let z=r.unit(if r.magnitude(z0)<0.0000001f64 {r.cross(alt,y)} else {z0});
    return r.Matrix{x:r.cross(y,z),y:y,z:z};
}
pub fn projected(pts:List<r.Point>,guide:r.Point)->List<r.Matrix> {
    var out:Buffer<r.Matrix>=Buffer.empty();
    var hint:r.Point=guide;
    var i:u32=0;
    for p in pts {
        let a=if i>0 {pts.at_or(i-1,p)} else {p};
        let f=axes(r.sub(pts.at_or(i+1,p),a),hint);
        out=out.push(f);
        hint=f.x;
        i=i+1;
    }
    return out.freeze();
}

fn tau()->f64 {return 6.283185307179586f64;}
pub fn line(a:r.Point,b:r.Point,n:u32)->List<r.Point> {
    let size=intervals(n,8);
    return steps(size+1).map(fn(i)=>g.lerp(a,b,fraction(i,size)));
}
pub fn arc(c:r.Point,radius:f64,start:f64,end:f64,n:u32,axis:r.Point)->List<r.Point> {
    let basis=core.plane(axis);
    let size=intervals(n,16);
    return steps(size+1).map(fn(i)=>core.arc(c,basis,radius,core.interval(start,end,f64_from_u32(i),f64_from_u32(size))));
}
pub fn circle(c:r.Point,radius:f64,n:u32,axis:r.Point)->List<r.Point> {
    return arc(c,radius,0f64,tau(),intervals(n,24),axis);
}
fn radial(c:r.Point,radius:f64,h:f64,t:f64,turns:f64)->r.Point {
    let a=t*turns*tau();
    return r.point(c.x+radius*math.cos(a),c.y+h*t,c.z+radius*math.sin(a));
}
pub fn helix(c:r.Point,radius:f64,h:f64,turns:f64,n:u32)->List<r.Point> {
    let count=if n==0 {ceil(turns*16f64)} else {f64_from_u32(n)};
    if count<0f64 || is_nan(count) {return [];}
    if count==0f64 {return [r.point(math.nan(),math.nan(),math.nan())];}
    return steps(g.unsigned(count)+1).map(fn(i)=>core.helix(c,radius,h,turns,f64_from_u32(i)/count));
}
pub fn spiral(c:r.Point,inner:f64,outer:f64,turns:f64,n:u32)->List<r.Point> {
    let count=if n==0 {ceil(turns*20f64)} else {f64_from_u32(n)};
    if count<0f64 || is_nan(count) {return [];}
    if count==0f64 {return [r.point(math.nan(),c.y,math.nan())];}
    return steps(g.unsigned(count)+1).map(fn(i)=>core.spiral(c,inner,outer,turns,f64_from_u32(i)/count));
}
pub fn star(c:r.Point,outer:f64,inner:f64,points:u32)->List<r.Point> {
    if points==0 {return [];}
    let n=2*points;
    return steps(n+1).map(fn(i)=>radial(c,if rem_or(i,2,0)==0 {outer} else {inner},0f64,fraction(i,n),1f64));
}
pub fn bezier(a:r.Point,b:r.Point,c:r.Point,d:r.Point,n:u32)->List<r.Point> {
    let size=intervals(n,16);
    var out:Buffer<r.Point>=Buffer.empty();
    for i in steps(size+1) {
        let t=fraction(i,size);
        let u=1f64-t;
        let ab=r.add(r.scale(a,u*u*u),r.scale(b,3f64*u*u*t));
        let abc=r.add(ab,r.scale(c,3f64*u*t*t));
        out=out.push(r.add(abc,r.scale(d,t*t*t)));
    }
    return out.freeze();
}
// Clamp control indices independently of the cubic evaluation order.
// A normalized profile at t=1 still evaluates its last interval at u=1.
record Span {before:u32,start:u32,end:u32,after:u32,}
pub fn controlSpan(size:u32,index:u32)->Span {
    if size<2 {return Span{before:0,start:0,end:0,after:0};}
    let i=if index>=size-1 {size-2} else {index};
    return Span{before:if i==0 {0} else {i-1},start:i,end:i+1,after:if i+2<size {i+2} else {i+1}};
}
pub fn cardinal(a:f64,b:f64,c:f64,d:f64,t:f64)->f64 {
    let t2=t*t;
    let t3=t2*t;
    return 0.5f64*(2f64*b+(c-a)*t+(2f64*a-5f64*b+4f64*c-d)*t2+(-a+3f64*b-3f64*c+d)*t3);
}
pub fn catmull(a:r.Point,b:r.Point,c:r.Point,d:r.Point,t:f64)->r.Point {
    return r.point(cardinal(a.x,b.x,c.x,d.x,t),cardinal(a.y,b.y,c.y,d.y,t),cardinal(a.z,b.z,c.z,d.z,t));
}
pub fn spline(pts:List<r.Point>,per:u32)->List<r.Point> {
    let n=intervals(per,6);
    let size=length(pts);
    if size<3 {return resample(pts,n);}
    var out:Buffer<r.Point>=Buffer.empty();
    let divisions=steps(n);
    for i in steps(size-1) {
        let q=controlSpan(size,i);
        let b=pts.at_or(q.start,r.zero());
        let a=pts.at_or(q.before,b);
        let c=pts.at_or(q.end,b);
        let d=pts.at_or(q.after,c);
        for j in divisions {out=out.push(catmull(a,b,c,d,fraction(j,n)));}
    }
    return out.push(pts.at_or(size-1,r.zero())).freeze();
}

// kp-curve.place resamples before orienting each copy. Its placement
// matrix stores T, N, B as rows, unlike the columns of a path frame.
record Placement {p:r.Point,t:f64,tangent:r.Point,normal:r.Point,binormal:r.Point,matrix:r.Matrix,}
record Tilt {lo:f64,hi:f64,}
record Spacing {up:r.Point,from:f64,to:f64,n:u32,gap:f64,roll:f64,seed:f64,tilt:Option<Tilt>,}
pub fn spacing()->Spacing {
    return Spacing{up:yaxis(),from:0f64,to:1f64,n:0,gap:0.5f64,roll:0f64,seed:1f64,tilt:None};
}
fn copyAt(fr:List<Frame>,t:f64,twist:f64)->Placement {
    let sections=length(fr)-1;
    let empty=frame(r.zero(),r.zero(),r.zero(),0f64);
    let f=t*f64_from_u32(sections);
    let j=g.unsigned(r.min(f64_from_u32(sections-1),floor(f)));
    let u=f-f64_from_u32(j);
    let first=fr.at_or(j,empty);
    let last=fr.at_or(j+1,empty);
    let axes=core.orient(first.tangent,last.tangent,first.normal,last.normal,u,twist);
    return Placement{p:g.lerp(first.p,last.p,u),t:t,tangent:axes.x,normal:axes.y,binormal:axes.z,matrix:axes};
}
pub fn place(pts:List<r.Point>,o:Spacing)->List<Placement> {
    if length(pts)==0 {return [];}
    let sections=if length(pts)>2 {length(pts)*4} else {8};
    let fr=frames(resample(pts,sections),o.up);
    let total=arcLength(pts);
    let a=o.from*total;
    let b=o.to*total;
    let gap=if o.gap==0f64 {0.5f64} else {o.gap};
    let n=if o.n==0 {g.unsigned(core.placeCount(a,b,gap))} else {o.n};
    let seed=if o.seed==0f64 {1f64} else {o.seed};
    var state:f64=seed*9301f64+49297f64;
    var out:Buffer<Placement>=Buffer.empty();
    for i in steps(n) {
        let t=core.position(a,b,f64_from_u32(n),f64_from_u32(i),if total==0f64 {1f64} else {total});
        state=core.randomStep(state);
        let draw=state;
        let twist=o.roll*f64_from_u32(i)+o.tilt.fold(fn(v)=>core.tilt(v.lo,v.hi,draw),fn(e)=>0f64);
        out=out.push(copyAt(fr,t,twist));
    }
    return out.freeze();
}
