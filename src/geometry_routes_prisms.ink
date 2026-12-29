module Studio.GeometryRoutesPrisms;
import "geometry_routes_elevation.ink" as e;
import "geometry_routes_sight.ink" as s;
import "geometry_routes_convex.ink" as cv;
import "geometry_routes_hull.ink" as hull;
import "geometry_routes_obstacles.ink" as obs;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "rig.ink" as v;
import "js_math.ink" as js;

record Link {points:List<v.Point>,through:List<u32>,direction:String,}
record Options {profile:e.Options,maxLength:f64,spacing:f64,waypoints:List<v.Point>,links:List<Link>,}
record Tunnel {index:u32,path:List<v.Point>,bypass:List<u32>,direction:String,spans:List<f64>,length:f64,}
record Solid {index:u32,min:f64,max:f64,ring:cv.Ring,}
record Program {start:v.Point,end:v.Point,o:Options,floor:Bool,tunnels:List<Tunnel>,solids:List<Solid>,
    sites:List<p.UV>,heights:List<f64>,tests:u32,status:String,}
pub fn defaults()->Options {
    return Options{profile:e.defaults(),maxLength:1e7f64,spacing:0.25f64,waypoints:[],links:[]};
}
pub fn link(points:List<v.Point>,through:List<u32>)->Link {
    return Link{points:points,through:through,direction:"both"};
}
fn valid(a:v.Point,b:v.Point,prisms:List<e.Prism>,o:Options)->Bool {
    return hull.point(a) && hull.point(b) && m.dist(a,b)>1e-9f64 && e.heights(a.y,b.y,o.profile) &&
        o.profile.maxGrade>1e-9f64 && is_finite(o.maxLength) && o.maxLength>1e-9f64 &&
        is_finite(o.spacing) && o.spacing>1e-9f64 && length(prisms)<=500 && length(o.links)<=64 &&
        foldl(o.waypoints,true,fn(pt)=>fn(ok)=>ok && hull.point(pt));
}
fn point(path:List<v.Point>,i:u32)->v.Point {return path.at_or(i,v.zero());}
fn first(path:List<v.Point>)->v.Point {return point(path,0);}
fn last(path:List<v.Point>)->v.Point {return point(path,length(path)-1);}
fn validLink(x:Link,size:u32)->Bool {
    return s.direction(x.direction) && length(x.points)>=2 && length(x.points)<=18 &&
        foldl(x.points,true,fn(pt)=>fn(ok)=>ok && hull.point(pt)) && m.dist(first(x.points),last(x.points))>1e-9f64 &&
        foldl(x.through,true,fn(i)=>fn(ok)=>ok && i<size);
}
fn tunnel(index:u32,x:Link)->Tunnel {
    let spans=x.points.drop(1).map_indexed(fn(i)=>fn(b)=>m.dist(point(x.points,i),b));
    let distance=foldl(spans,0f64,fn(value)=>fn(acc)=>acc+value);
    return Tunnel{index:index,path:x.points,bypass:x.through,direction:x.direction,spans:spans,length:distance};
}
fn links(items:List<Link>,size:u32)->Result<List<Tunnel>,String> {
    var out:Buffer<Tunnel>=Buffer.empty();
    var issue:String="";
    for x in items {
        if issue=="" {
            if !validLink(x,size) {issue="Prism links need distinct XYZ endpoints, at most sixteen bends and valid prism indices";}
            else {
                let t=tunnel(out.len(),x);
                if length(t.spans.filter(fn(z)=>z<=1e-9f64))>0 {issue="Prism links require nonzero spans";}
                out=out.push(t);
            }
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(out.freeze());
}

// Clip both vertical and planar constraints against one segment parameter.
// The upper and lower faces are open for travel along the boundary.
fn volume(a:v.Point,b:v.Point,solid:Solid,prior:u32,limit0:u32)->cv.Clip {
    let low=cv.clip(cv.interval0(),a.y-solid.min-1e-9f64,b.y-solid.min-1e-9f64);
    let both=cv.clip(low,solid.max-a.y-1e-9f64,solid.max-b.y-1e-9f64);
    return cv.interval(plan.vec(a),plan.vec(b),solid.ring.edges,both,1e-9f64,prior,limit0);
}
fn blockedPin(d:Program,pt:v.Point,prior:u32)->obs.Hit {
    var hit:obs.Hit=obs.hit(false,prior);
    for solid in d.solids {
        if !hit.blocked && hit.tests<=d.o.profile.maxTests && pt.y>solid.min+1e-9f64 && pt.y<solid.max-1e-9f64 {
            hit=obs.convexHit(plan.vec(pt),plan.vec(pt),solid.ring.edges,hit.tests,d.o.profile.maxTests);
        }
    }
    return hit;
}
fn blocked(d:Program,a:v.Point,b:v.Point,bypass:List<u32>,prior:u32)->obs.Hit {
    let run=js.hypot(b.x-a.x,b.z-a.z);
    if m.abs(b.y-a.y)>d.o.profile.maxGrade*run+1e-9f64 {return obs.hit(true,prior);}
    let box=cv.bounds(plan.vec(a),plan.vec(b));
    let lo=js.min(a.y,b.y);
    let hi=js.max(a.y,b.y);
    let limit0=d.o.profile.maxTests;
    var hit:obs.Hit=obs.hit(false,prior);
    for solid in d.solids {
        if !hit.blocked && hit.tests<=limit0 {
            hit=obs.hit(false,hit.tests+1);
            if hit.tests<=limit0 && !obs.member(bypass,solid.index) && lo<solid.max-1e-9f64 &&
                hi>solid.min+1e-9f64 && cv.overlap(box,solid.ring.box) {
                let span=volume(a,b,solid,hit.tests,limit0);
                hit=obs.hit(cv.intersects(span.span),span.tests);
            }
        }
    }
    return hit;
}
fn within(pt:v.Point,o:e.Options)->Bool {return pt.y>=o.minHeight && pt.y<=o.maxHeight;}
fn reachable(d:Program,t:Tunnel)->Bool {
    let a=first(t.path);
    let b=last(t.path);
    let forward=m.dist(d.start,a)+m.dist(b,d.end);
    let reverse=m.dist(d.start,b)+m.dist(a,d.end);
    return t.length+js.min(forward,reverse)<=d.o.maxLength+1e-9f64 &&
        foldl(t.path,true,fn(pt)=>fn(ok)=>ok && within(pt,d.o.profile));
}
fn bits(x:f64)->u64 {return f64_bits(if x==0f64 {0f64} else {x});}
fn key(pt:p.UV)->u64 {return bits(pt.x)*1099511628211^bits(pt.y);}
record Locations {sites:Buffer<p.UV>,buckets:Map<u64,List<p.UV>>,}
fn include(pt:p.UV,locations:Locations)->Locations {
    let id=key(pt);
    let existing=locations.buckets.get_or(id,[]);
    if foldl(existing,false,fn(q)=>fn(found)=>found || pt==q) {return locations;}
    return Locations{sites:locations.sites.push(pt),buckets:locations.buckets.set(id,existing.concat([pt]))};
}
fn height(heights:List<f64>,y:f64,o:e.Options)->List<f64> {
    if y<o.minHeight || y>o.maxHeight || foldl(heights,false,fn(h)=>fn(found)=>found || h==y) {return heights;}
    return heights.concat([y]);
}
record Survey {locations:Locations,heights:List<f64>,solids:Buffer<Solid>,tests:u32,status:String,}
fn addSites(a:p.UV,b:p.UV,ring:List<p.UV>,span:cv.Span,prior:Locations)->Locations {
    var locations:Locations=prior;
    for q in ring {locations=include(q,locations);}
    if cv.intersects(span) {
        for t in [span.lo,span.hi] {
            if t>1e-9f64 && t<1f64-1e-9f64 {locations=include(cv.mix(a,b,t),locations);}
        }
    }
    return locations;
}
fn survey(a:p.UV,b:p.UV,prism:e.Prism,index:u32,o:e.Options,state:Survey)->Survey {
    if !e.valid(prism) {return Survey{..state,status:"Prism routes need convex footprints and positive height intervals"};}
    if prism.min>=o.maxHeight || prism.max<=o.minHeight {return state;}
    if length(prism.ring)>o.maxVertices {return Survey{..state,status:"budget"};}
    let shape=cv.convexRing(prism.ring,o.maxTests-state.tests);
    let tests=state.tests+shape.tests;
    if shape.issue!="" {return Survey{..state,status:shape.issue,tests:tests};}
    let solid=Solid{index:index,min:prism.min,max:prism.max,ring:shape.ring};
    let hit=cv.interval(a,b,solid.ring.edges,cv.interval0(),0f64,tests,o.maxTests);
    if hit.tests>o.maxTests {return Survey{..state,status:"budget",tests:hit.tests};}
    let locations=addSites(a,b,prism.ring,hit.span,state.locations);
    let heights=height(height(state.heights,prism.min,o),prism.max,o);
    return Survey{locations:locations,heights:heights,solids:state.solids.push(solid),tests:hit.tests,status:""};
}
fn prepare(a:v.Point,b:v.Point,prisms:List<e.Prism>,o:Options,floor0:Bool)->Result<Program,String> {
    if !valid(a,b,prisms,o) {return Err("Prism routes need finite pins, clearance volumes and valid search limits");}
    let tunnels=links(o.links,length(prisms))?;
    let locations=Locations{sites:Buffer.empty(),buckets:Map.empty()};
    let levels=height([a.y],b.y,o.profile);
    var state:Survey=Survey{locations:locations,heights:levels,solids:Buffer.empty(),tests:0,status:""};
    var i:u32=0;
    for prism in prisms {
        if state.status=="" {state=survey(plan.vec(a),plan.vec(b),prism,i,o.profile,state);}
        i=i+1;
    }
    if state.status!="" && state.status!="budget" {return Err(state.status);}
    return Ok(Program{start:a,end:b,o:o,floor:floor0,tunnels:tunnels,solids:state.solids.freeze(),
        sites:state.locations.sites.freeze(),heights:state.heights,tests:state.tests,status:state.status});
}
