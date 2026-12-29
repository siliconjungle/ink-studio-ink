module Studio.GeometryRoutesGuide;
import "geometry_routes_sight.ink" as sight;
import "geometry_routes_obstacles.ink" as obs;
import "geometry_routes_convex.ink" as cv;
import "geometry_profile.ink" as p;
import "geometry_planes.ink" as sort;
import "rig.ink" as v;
import "js_math.ink" as js;

record Leg {a:p.UV,b:p.UV,run:f64,from:f64,box:p.Span,}
record Guide {points:List<p.UV>,legs:List<Leg>,stations:List<f64>,total:f64,}
fn leg(a:p.UV,b:p.UV,from:f64)->Leg {
    return Leg{a:a,b:b,from:from,run:obs.span(a,b),box:cv.bounds(a,b)};
}
fn prepare(points:List<p.UV>,message:String)->Result<Guide,String> {
    var legs:Buffer<Leg>=Buffer.empty();
    var stations:Buffer<f64>=Buffer.empty();
    stations=stations.push(0f64);
    var a:p.UV=p.get(points,0);
    var from:f64=0f64;
    var ok:Bool=true;
    for b in points.drop(1) {
        let section=leg(a,b,from);
        from=from+section.run;
        ok=ok && section.run>1e-9f64 && from<=1e6f64;
        legs=legs.push(section);
        stations=stations.push(from);
        a=b;
    }
    if !ok {return Err(message);}
    return Ok(Guide{points:points,legs:legs.freeze(),stations:stations.freeze(),total:from});
}
fn first(points:List<p.UV>)->p.UV {return p.get(points,0);}
fn last(points:List<p.UV>)->p.UV {return p.get(points,length(points)-1);}
fn at(g:Guide,station:f64)->p.UV {
    if station<=1e-9f64 {return first(g.points);}
    if station>=g.total-1e-9f64 {return last(g.points);}
    var done:Bool=false;
    var pt:p.UV=first(g.points);
    for s in g.legs {
        if !done && station<=s.from+s.run+1e-9f64 {
            pt=cv.mix(s.a,s.b,v.sat((station-s.from)/s.run));
            done=true;
        }
    }
    return pt;
}
fn between(g:Guide,from:f64,to:f64)->List<p.UV> {
    var points:Buffer<p.UV>=Buffer.empty();
    points=points.push(at(g,from));
    var i:u32=0;
    for station in g.stations {
        if station>from+1e-9f64 && station<to-1e-9f64 {points=points.push(p.get(g.points,i));}
        i=i+1;
    }
    return points.push(at(g,to)).freeze();
}
fn clip(s:Leg,ring:cv.Ring,prior:u32,limit0:u32)->cv.Clip {
    let checks=prior+1;
    if checks>limit0 || !cv.overlap(s.box,ring.box) {return cv.Clip{span:cv.miss(),tests:checks};}
    let hit=cv.interval(s.a,s.b,ring.edges,cv.interval0(),1e-9f64,checks,limit0);
    if !cv.intersects(hit.span) {return cv.Clip{span:cv.miss(),tests:hit.tests};}
    return cv.Clip{span:cv.Span{lo:s.from+hit.span.lo*s.run,hi:s.from+hit.span.hi*s.run},tests:hit.tests};
}
// Reunite overlapping intervals in station order. Exact ties in the
// starting station always merge with the maximum ending station.
fn merge(spans:List<cv.Span>)->List<cv.Span> {
    var out:Buffer<cv.Span>=Buffer.empty();
    for k in sort.order(spans.map(fn(w)=>w.lo)) {
        let w=spans.at_or(k,cv.miss());
        let n=out.len();
        if n==0 {out=out.push(w);}
        else {
            let prev=out.at_or(n-1,cv.miss());
            if w.lo<=prev.hi+1e-9f64 {out=out.set(n-1,cv.Span{lo:prev.lo,hi:js.max(prev.hi,w.hi)});}
            else {out=out.push(w);}
        }
    }
    return out.freeze();
}
fn cap(w:sight.Work,maxTests:u32)->sight.Work {return if w.tests>maxTests {sight.Work{..w,tests:maxTests}} else {w};}
fn add(w:sight.Work,b:sight.Work)->sight.Work {return sight.Work{pairs:w.pairs+b.pairs,tests:w.tests+b.tests};}
