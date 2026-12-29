module Studio.GeometryRoutesCorridor;
import "geometry_routes_convex.ink" as cv;
import "geometry_profile.ink" as p;
import "geometry_planes.ink" as sort;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "js_math.ink" as js;

// Intersect the candidate segment with each guide cap and the rectangular
// strip between caps. A splice is safe only if the union covers [0,1].
fn slab(origin:f64,speed:f64,lo:f64,hi:f64)->cv.Span {
    if m.abs(speed)<=1e-9f64 {
        if origin<lo-1e-9f64 || origin>hi+1e-9f64 {return cv.miss();}
        return cv.Span{lo: -js.infinity(),hi:js.infinity()};
    }
    let a=(lo-origin)/speed;
    let b=(hi-origin)/speed;
    return cv.Span{lo:js.min(a,b),hi:js.max(a,b)};
}
fn cap(offset:p.UV,delta:p.UV,square:f64,radius:f64)->cv.Span {
    let r2=radius*radius;
    if square<=1e-18f64 {
        return if plan.dot(offset,offset)<=r2+1e-9f64 {cv.interval0()} else {cv.miss()};
    }
    let mid= -plan.dot(offset,delta)/square;
    let x=offset.x+delta.x*mid;
    let y=offset.y+delta.y*mid;
    let r=r2-x*x-y*y;
    if r< -1e-9f64 {return cv.miss();}
    let reach=sqrt(js.max(0f64,r)/square);
    return cv.Span{lo:mid-reach,hi:mid+reach};
}
fn rectangle(offset:p.UV,delta:p.UV,axis:p.UV,radius:f64)->cv.Span {
    let len=plan.size(axis);
    let dir=p.uv(axis.x/len,axis.y/len);
    let along=slab(plan.dot(offset,dir),plan.dot(delta,dir),0f64,len);
    let across=slab(plan.cross(dir,offset),plan.cross(dir,delta),-radius,radius);
    return cv.Span{lo:js.max(along.lo,across.lo),hi:js.min(along.hi,across.hi)};
}
fn add(spans:Buffer<cv.Span>,next:cv.Span)->Buffer<cv.Span> {
    if next.lo>next.hi+1e-9f64 || next.hi< -1e-9f64 || next.lo>1f64+1e-9f64 {return spans;}
    return spans.push(cv.Span{lo:js.max(0f64,next.lo),hi:js.min(1f64,next.hi)});
}
fn covered(spans:List<cv.Span>)->Bool {
    var end:f64=0f64;
    for i in sort.order(spans.map(fn(s)=>s.lo)) {
        let s=spans.at_or(i,cv.miss());
        if s.lo<=end+1e-9f64 {end=js.max(end,s.hi);}
    }
    return end>=1f64-1e-9f64;
}
fn within(a:p.UV,b:p.UV,guide:List<p.UV>,radius:f64)->Bool {
    let delta=plan.sub(b,a);
    let sq=plan.dot(delta,delta);
    var spans:Buffer<cv.Span>=Buffer.empty();
    var i:u32=0;
    for q in guide {
        let offset=plan.sub(a,q);
        spans=add(spans,cap(offset,delta,sq,radius));
        if i+1<length(guide) {spans=add(spans,rectangle(offset,delta,plan.sub(p.get(guide,i+1),q),radius));}
        i=i+1;
    }
    return covered(spans.freeze());
}
