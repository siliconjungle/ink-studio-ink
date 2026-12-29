module Studio.GeometryRoutesFlightsTests;
import "../src/geometry_routes_flights.ink" as t;
import "../src/geometry_routes_elevation.ink" as e;
import "../src/geometry_routes_projection.ink" as projection;
import "../src/geometry_routes_sight.ink" as s;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_plans.ink" as plan;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as v;
import "../src/js_math.ink" as js;

fn q(x:f64,y:f64)->p.UV {return p.uv(x,y);}
fn box(a:f64,b:f64,c:f64,d:f64)->List<p.UV> {return [q(a,c),q(b,c),q(b,d),q(a,d)];}
fn unwrap(result:Result<t.Outcome,String>)->t.Outcome {return result.fold(fn(x)=>x,fn(err)=>t.empty(err,s.zero()));}
fn work(pairs:u32,tests:u32)->s.Work {return s.Work{pairs:pairs,tests:tests};}
fn flight(a:u32,b:u32)->t.Flight {return t.Flight{first:a,last:b};}
fn guide()->List<p.UV> {return [q(0f64,0f64),q(2f64,0f64),q(2f64,2f64),q(4f64,2f64),q(4f64,4f64)];}
fn prism()->e.Prism {return e.Prism{ring:box(1.6f64,2.4f64,1.25f64,1.75f64),min: -1f64,max:1.3f64};}
fn options()->t.Options {
    let o=e.Options{..e.defaults(),minHeight:0.2f64,maxHeight:2f64,maxGrade:0.7f64};
    return t.Options{profile:o,maxLength:9f64};
}
fn grade(result:t.Outcome,limit0:f64)->Bool {
    var ok:Bool=true;
    var i:u32=0;
    for b in result.points.drop(1) {
        let a=result.points.at_or(i,v.zero());
        let ds=result.stations.at_or(i+1,0f64)-result.stations.at_or(i,0f64);
        let dd=result.distances.at_or(i+1,0f64)-result.distances.at_or(i,0f64);
        ok=ok && ds>0f64 && m.abs(b.y-a.y)<=limit0*ds+1e-8f64 && m.abs(dd-m.dist(b,a))<1e-10f64;
        i=i+1;
    }
    return ok;
}
fn entry(data:t.Outcome,i:u32)->projection.Crossing {
    return data.crossings.at_or(i,projection.Crossing{prism:1000,from:0f64,to:0f64});
}
fn retained(result:t.Outcome)->Bool {
    let points=result.points;
    let kept=points.map(fn(pt)=>plan.vec(pt)).filter(fn(pt)=>pt.y==0f64 || pt.y==2f64 || pt.y==4f64);
    return kept==guide() && points.at_or(0,v.zero())==v.point(0f64,0.4f64,0f64) && points.at_or(6,v.zero())==v.point(4f64,0.4f64,4f64) &&
        points.at_or(2,v.zero()).y==1.3f64 && points.at_or(3,v.zero()).y==1.3f64 && m.abs(points.at_or(1,v.zero()).y-0.9538461536757397f64)<1e-10f64;
}
fn test_continuous_flights()->Bool {
    let result=unwrap(t.guideElevation(guide(),0.4f64,0.4f64,[prism()],options()));
    let cross=entry(result,0);
    return length(result.flights)==3 && result.status=="ok" && result.flights==[flight(0,2),flight(2,3),flight(3,6)] &&
        result.work==work(13,69) && length(result.crossings)==1 && cross.prism==0 &&
        m.abs(cross.from-3.25f64)<1e-7f64 && m.abs(cross.to-3.75f64)<1e-7f64 &&
        m.abs(result.length-8.216562817774646f64)<1e-10f64 && retained(result) && grade(result,0.7f64);
}
fn test_reverse_and_limits()->Bool {
    let opts=options();
    let rev=unwrap(t.guideElevation(plan.reverse(guide()),0.4f64,0.4f64,[prism()],opts));
    let short=unwrap(t.guideElevation(guide(),0.4f64,0.4f64,[prism()],t.Options{..opts,maxLength:8f64}));
    let early=t.Options{..opts,profile:e.Options{..opts.profile,maxTests:7}};
    let late=t.Options{..opts,profile:e.Options{..opts.profile,maxTests:68}};
    let scanning=unwrap(t.guideElevation(guide(),0.4f64,0.4f64,[prism()],early));
    let searching=unwrap(t.guideElevation(guide(),0.4f64,0.4f64,[prism()],late));
    return rev.status=="ok" && rev.flights==[flight(0,3),flight(3,4),flight(4,6)] && m.abs(rev.length-8.216562817774646f64)<1e-10f64 &&
        short.status=="unreachable" && scanning.status=="budget" && scanning.work==work(0,7) &&
        searching.status=="budget" && searching.work==work(13,68);
}
fn test_repeat_crossings()->Bool {
    let path=[q(0f64,0f64),q(4f64,0f64),q(4f64,2f64),q(0f64,2f64)];
    let slab=e.Prism{ring:box(1f64,2f64,-1f64,3f64),min:1.2f64,max:3f64};
    let profile=e.Options{..e.defaults(),minHeight:0.3f64,maxHeight:2f64,maxGrade:0.9f64};
    let opts=t.Options{..t.defaults(),profile:profile};
    let result=unwrap(t.guideElevation(path,1.6f64,1.6f64,[slab],opts));
    let pin=unwrap(t.guideElevation([q(1.5f64,0f64),q(4f64,0f64)],1.6f64,1.6f64,[slab],opts));
    return length(result.crossings)==2 && result.status=="ok" && result.work==work(33,166) &&
        entry(result,1).from>entry(result,0).to && entry(result,1).prism==0 &&
        result.points.map(fn(pt)=>pt.y)==[1.6f64,1.2f64,1.2f64,1.2f64,1.2f64,1.6f64] &&
        pin.status=="blocked-pin" && pin.work==work(0,20);
}
fn horizontal()->List<p.UV> {return [q(0f64,0f64),q(2f64,0f64),q(6f64,0f64),q(10f64,0f64)];}
fn gate(a:f64,b:f64)->e.Prism {return e.Prism{ring:box(a,b,-1f64,1f64),min: -1f64,max:1f64};}
fn test_merge()->Bool {
    let first=[gate(3f64,6.5f64),gate(1.5f64,4f64)];
    let opts=t.Options{..t.defaults(),profile:e.Options{..e.defaults(),maxVertices:6}};
    let joined=unwrap(t.guideElevation(horizontal(),0.45f64,0.45f64,first.concat([gate(6.4f64,8f64)]),opts));
    let separate=unwrap(t.guideElevation(horizontal(),0.45f64,0.45f64,first.concat([gate(6.5f64,8f64)]),opts));
    return joined.status=="ok" && joined.work==work(11,114) && joined.flights==[flight(0,1),flight(1,4),flight(4,5)] &&
        joined.crossings.map(fn(c)=>c.prism)==[0,1,2] && entry(joined,1).from<entry(joined,0).from &&
        m.abs(joined.length-10.171901382039282f64)<1e-10f64 && separate.status=="budget" && separate.work==work(0,77);
}
fn test_outside_height()->Bool {
    let high=e.Prism{..gate(1.5f64,6f64),min:2f64,max:3f64};
    let opts=t.Options{..t.defaults(),profile:e.Options{..e.defaults(),maxHeight:1.5f64}};
    let result=unwrap(t.guideElevation(horizontal(),0.45f64,0.45f64,[high],opts));
    return result.status=="ok" && result.work==work(1,29) && length(result.crossings)==1 && result.flights==[flight(0,3)] &&
        result.points.map(fn(pt)=>plan.vec(pt))==horizontal() && result.length==10f64;
}
fn test_invalid()->Bool {
    let bad=e.Prism{..prism(),max: -1f64};
    let short="Guide elevations need nonzero spans within the station range";
    let invalid="Guide elevations need finite XZ vertices, pins, clearance prisms and work limits";
    let malformed="Guide elevations need convex footprints and positive height intervals";
    return t.guideElevation([q(0f64,0f64),q(0f64,0f64)],0.4f64,0.4f64,[],options())==Err(short) &&
        t.guideElevation([q(0f64,0f64),q(1e6f64,1e6f64)],0.4f64,0.4f64,[],options())==Err(short) &&
        t.guideElevation(guide(),0.4f64,0.4f64,[bad],options())==Err(malformed) &&
        t.guideElevation(guide(),0.4f64,js.nan(),[],options())==Err(invalid);
}
