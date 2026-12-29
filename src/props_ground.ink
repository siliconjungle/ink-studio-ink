module Studio.PropsGround;
import "props_library.ink" as p;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as js;

// A finder asks the prepared scene for a projection at a time. Supply the
// scene's height to ground(), or use project() for a distance-only field.
// Keep the same prepared scene for all trials in a single finder call.
record Field {
    top:f64,depth:f64,height:Option<p.Range>,slope:p.Range,
    sun:r.Point,shade:Option<p.Range>,
}
record Target {x:f64,z:f64,yaw:f64,s:f64,scatter:Bool,lift:f64,field:Field,}
pub fn field()->Field {
    return Field{top:12f64,depth:30f64,height:None,slope:p.span(0.7f64,1f64),
        sun:r.unit(r.point(-0.5f64,0.8f64,0.45f64)),shade:None};
}
pub fn target(f:Field,at:p.XZ,yaw:f64,s:f64,scatter:Bool,lift:f64)->Target {
    let depth=if js.truthy(f.depth) {f.depth} else {30f64};
    return Target{x:at.x,z:at.z,yaw:yaw,s:s,scatter:scatter,lift:lift,field:Field{..f,depth:depth}};
}
fn normalize(x:f64,y:f64,z:f64)->r.Point {
    let len=m.hypot_all([x,y,z]);
    let d=if js.truthy(len) {len} else {1f64};
    return r.point(x/d,y/d,z/d);
}
fn normal(a:r.Point,sdf:fn(r.Point)->f64)->r.Point {
    let x=sdf(r.Point{..a,x:a.x+0.02f64})-sdf(r.Point{..a,x:a.x-0.02f64});
    let y=sdf(r.Point{..a,y:a.y+0.02f64})-sdf(r.Point{..a,y:a.y-0.02f64});
    let z=sdf(r.Point{..a,z:a.z+0.02f64})-sdf(r.Point{..a,z:a.z-0.02f64});
    return normalize(x,y,z);
}
fn outside(x:f64,bounds:Option<p.Range>)->Bool {
    return bounds.fold(fn(a)=>x<a.lo || x>a.hi,fn(u)=>false);
}
fn missed(q:Target,y:f64)->Bool {
    // ko-grow.scatter accepts +/-1e8 and checks both slope bounds.
    // kpy-props.ground uses open height sentinels and only the lower slope.
    let bad=if q.scatter {y>1e8f64 || y< -1e8f64} else {!(y<1e8f64 && y> -1e8f64)};
    return bad || outside(y,q.field.height);
}
record Light {t:f64,lit:f64,}
fn advance(ray:Light,h:f64)->Light {
    if h<0.01f64 {return Light{t:10f64,lit:0f64};}
    let lit=if h<0.9f64 {m.min(ray.lit,6f64*h/ray.t)} else {ray.lit};
    return Light{t:ray.t+m.max(0.08f64,h),lit:lit};
}
fn sun(a:r.Point,n:r.Point,dir:r.Point,sdf:fn(r.Point)->f64)->f64 {
    let start=r.add(a,r.scale(n,0.06f64));
    let initial=Light{t:0.1f64,lit:1f64};
    let end=repeat_until(24,initial,fn(v)=>v.t>=10f64,fn(i)=>fn(v)=>
        advance(v,sdf(r.add(start,r.scale(dir,v.t)))));
    return end.lit;
}
fn site(q:Target,a:r.Point,n:r.Point,light:f64)->Option<p.Site> {
    if q.scatter && outside(light,q.field.shade) {return None;}
    let yaw=if js.truthy(q.yaw) {q.yaw} else {0f64};
    return Some(p.Site{p:a,n:n,yaw:yaw,s:q.s,sun:if q.scatter {Some(light)} else {None},mid:None,center:None});
}
pub fn ground(q:Target,y:f64,sdf:fn(r.Point)->f64)->Option<p.Site> {
    if missed(q,y) {return None;}
    let a=r.point(q.x,y,q.z);
    let n=normal(a,sdf);
    if n.y<q.field.slope.lo || (q.scatter && n.y>q.field.slope.hi) {return None;}
    if q.lift>0f64 && sdf(r.Point{..a,y:y+q.lift})<0.01f64 {return None;}
    let light=if q.scatter {sun(a,n,q.field.sun,sdf)} else {1f64};
    return site(q,a,n,light);
}
pub fn plane(q:Target,y:f64)->Option<p.Site> {
    return ground(q,y,fn(a)=>a.y-y);
}

// src/sculpt.js heightAt. Starting inside the geometry is distinct from
// missing the surface below the depth limit. Both are rejected by ground.
record Ray {y:f64,d:f64,}
fn probe(q:Target,y:f64,sdf:fn(r.Point)->f64)->Ray {
    return Ray{y:y,d:sdf(r.point(q.x,y,q.z))};
}
fn descend(q:Target,sdf:fn(r.Point)->f64)->f64 {
    let start=probe(q,q.field.top,sdf);
    if start.d<0.02f64 {return 1e9f64;}
    let end=q.field.top-q.field.depth;
    let hit=repeat_until(320,start,fn(t)=>t.y<=end || t.d<0.02f64,fn(i)=>fn(t)=>
        probe(q,t.y-m.max(t.d*0.9f64,0.02f64),sdf));
    return if hit.d<0.02f64 {hit.y} else {-1e9f64};
}
pub fn project(q:Target,sdf:fn(r.Point)->f64)->Option<p.Site> {
    return ground(q,descend(q,sdf),sdf);
}
