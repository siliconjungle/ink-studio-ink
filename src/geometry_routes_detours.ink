module Studio.GeometryRoutesDetours;
import "geometry_routes_guide.ink" as guide;
import "geometry_routes_sight.ink" as s;
import "geometry_routes_visibility.ink" as vis;
import "geometry_routes_obstacles.ink" as obs;
import "geometry_routes_convex.ink" as cv;
import "geometry_routes_hull.ink" as hull;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "js_math.ink" as js;

record Options {reserved:List<List<p.UV>>,maxDeviation:f64,lead:f64,maxLength:f64,maxVertices:u32,maxTests:u32,}
record Splice {from:f64,to:f64,first:u32,last:u32,}
record Outcome {status:String,work:s.Work,points:List<p.UV>,splices:List<Splice>,length:f64,}
pub fn defaults()->Options {
    return Options{reserved:[],maxDeviation:2f64,lead:0.28f64,maxLength:1e6f64,maxVertices:360,maxTests:350000};
}
fn valid(points:List<p.UV>,obstacles:List<List<p.UV>>,o:Options)->Bool {
    return hull.ring(points,2,4096) && length(obstacles)+length(o.reserved)<=500 &&
        is_finite(o.maxDeviation) && o.maxDeviation>1e-9f64 && is_finite(o.lead) && o.lead>=0f64 &&
        is_finite(o.maxLength) && o.maxLength>1e-9f64 && s.controls(o.maxVertices,o.maxTests);
}
fn empty(status:String,work:s.Work)->Outcome {return Outcome{status:status,work:work,points:[],splices:[],length:0f64};}
record Solid {points:List<p.UV>,ring:cv.Ring,}
record Scan {solids:List<Solid>,tests:u32,status:String,}
fn prepare(rings:List<List<p.UV>>,limit0:u32)->Scan {
    var solids:Buffer<Solid>=Buffer.empty();
    var issue:String="";
    var tests:u32=0;
    for row in rings {
        if issue=="" {
            if !hull.ring(row,3,4096) {issue="Guide detours need convex obstacle footprints";}
            else {
                let shape=cv.convexRing(row,limit0-tests);
                tests=tests+shape.tests;
                issue=shape.issue;
                solids=solids.push(Solid{points:row,ring:shape.ring});
            }
        }
    }
    return Scan{solids:solids.freeze(),tests:tests,status:issue};
}
fn inside(q:p.UV,solid:Solid,prior:u32,limit0:u32)->obs.Hit {
    let tests=prior+1;
    if tests>limit0 || !cv.bounded(q,solid.ring.box) {return obs.hit(false,tests);}
    return obs.convexHit(q,q,solid.ring.edges,tests,limit0);
}
fn pins(g:guide.Guide,scan:Scan,limit0:u32)->obs.Hit {
    let ends=[guide.first(g.points),guide.last(g.points)];
    var result:obs.Hit=obs.hit(false,scan.tests);
    for solid in scan.solids {
        for q in ends {
            if !result.blocked && result.tests<=limit0 {result=inside(q,solid,result.tests,limit0);}
        }
    }
    return result;
}
record Windows {ranges:List<cv.Span>,tests:u32,}
fn windows(g:guide.Guide,solids:List<Solid>,prior:u32,o:Options)->Windows {
    var spans:Buffer<cv.Span>=Buffer.empty();
    var tests:u32=prior;
    for leg in g.legs {
        if tests<=o.maxTests {
            for solid in solids {
                if tests<=o.maxTests {
                    let hit=guide.clip(leg,solid.ring,tests,o.maxTests);
                    tests=hit.tests;
                    if hit.span.lo<=hit.span.hi {
                        let w=cv.Span{lo:js.max(0f64,hit.span.lo-o.lead),hi:js.min(g.total,hit.span.hi+o.lead)};
                        spans=spans.push(w);
                    }
                }
            }
        }
    }
    return Windows{ranges:guide.merge(spans.freeze()),tests:tests};
}
fn nearby(local:List<p.UV>,solids:List<Solid>,radius:f64)->List<Solid> {
    let first=guide.first(local);
    let box=foldl(local,cv.bounds(first,first),fn(pt)=>fn(area)=>cv.extend(area,pt));
    let pad=p.uv(radius,radius);
    let region=p.Span{lo:plan.sub(box.lo,pad),hi:plan.add(box.hi,pad)};
    return solids.filter(fn(solid)=>cv.overlap(region,solid.ring.box));
}
record Stops {waypoints:List<p.UV>,tests:u32,}
fn stops(local:List<p.UV>,solids:List<Solid>,prior:u32,limit0:u32)->Stops {
    var points:Buffer<p.UV>=Buffer.empty();
    var tests:u32=prior;
    for q in local.drop(1).take(length(local)-2) {
        var status:obs.Hit=obs.hit(false,tests);
        for solid in solids {
            if !status.blocked && status.tests<=limit0 {status=inside(q,solid,status.tests,limit0);}
        }
        tests=status.tests;
        if !status.blocked {points=points.push(q);}
    }
    return Stops{waypoints:points.freeze(),tests:tests};
}
fn repair(local:List<p.UV>,solids:List<Solid>,prior:u32,o:Options)->Result<s.Found,String> {
    let first=guide.first(local);
    let last=guide.last(local);
    if obs.near(first,last) {return Ok(s.result("unreachable",s.zero()));}
    let close=nearby(local,solids,o.maxDeviation);
    let usable=stops(local,close,prior,o.maxTests);
    let rings=close.map(fn(item)=>item.points);
    let size:u32=foldl(rings,length(usable.waypoints)+2,fn(row)=>fn(n)=>n+length(row));
    let work=s.Work{pairs:0,tests:usable.tests-prior};
    if size>o.maxVertices || usable.tests>=o.maxTests {return Ok(s.result("budget",work));}
    let opts=s.Options{..s.defaults(),maxVertices:o.maxVertices,maxTests:o.maxTests-usable.tests,waypoints:usable.waypoints};
    let rule=s.Rule{..s.open(),guide:local,deviation:o.maxDeviation};
    let found=vis.find(s.point(first,0f64),s.point(last,0f64),rings,opts,rule)?;
    let status=if found.status=="blocked-pin" {"unreachable"} else {found.status};
    return Ok(s.Found{..found,status:status,work:guide.add(work,found.work)});
}

// A splice retains both station cuts. All unaffected corners between
// consecutive repaired intervals stay on the original guide.
record Path {points:Buffer<p.UV>,last:p.UV,total:f64,}
record Run {path:Path,splices:Buffer<Splice>,previous:f64,work:s.Work,status:String,}
fn initial(g:guide.Guide,tests:u32)->Run {
    var pts:Buffer<p.UV>=Buffer.empty();
    let start=guide.first(g.points);
    let path=Path{points:pts.push(start),last:start,total:0f64};
    return Run{path:path,splices:Buffer.empty(),previous:0f64,work:s.Work{pairs:0,tests:tests},status:""};
}
fn push(path:Path,points:List<p.UV>)->Path {
    var out:Buffer<p.UV>=path.points;
    var prev:p.UV=path.last;
    var total:f64=path.total;
    for q in points.drop(1) {
        let run=obs.span(prev,q);
        if run>1e-9f64 {
            out=out.push(q);
            total=total+run;
            prev=q;
        }
    }
    return Path{points:out,last:prev,total:total};
}
fn splice(g:guide.Guide,o:Options,w:cv.Span,choice:Result<s.Found,String>,run:Run)->Run {
    let found=choice.fold(fn(data)=>data,fn(err)=>s.result(err,s.zero()));
    let work=guide.add(run.work,found.work);
    if work.tests>o.maxTests {return Run{..run,work:work,status:"budget"};}
    if found.status!="ok" {return Run{..run,work:work,status:found.status};}
    let left=push(run.path,guide.between(g,run.previous,w.lo));
    let first=left.points.len()-1;
    let right=push(left,found.points.map(fn(q)=>plan.vec(q)));
    let index=Splice{from:w.lo,to:w.hi,first:first,last:right.points.len()-1};
    return Run{path:right,splices:run.splices.push(index),previous:w.hi,work:work,status:""};
}
fn output(g:guide.Guide,o:Options,state:Run)->Result<Outcome,String> {
    if state.status=="unreachable" || state.status=="budget" {return Ok(empty(state.status,guide.cap(state.work,o.maxTests)));}
    if state.status!="" {return Err(state.status);}
    let path=push(state.path,guide.between(g,state.previous,g.total));
    if path.total>o.maxLength+1e-9f64 {return Ok(empty("unreachable",state.work));}
    return Ok(Outcome{status:"ok",work:state.work,points:path.points.freeze(),splices:state.splices.freeze(),length:path.total});
}
fn route(g:guide.Guide,solids:List<Solid>,scan:Windows,o:Options)->Result<Outcome,String> {
    let work=s.Work{pairs:0,tests:scan.tests};
    if scan.tests>o.maxTests {return Ok(empty("budget",guide.cap(work,o.maxTests)));}
    if length(scan.ranges)==0 {
        if g.total>o.maxLength+1e-9f64 {return Ok(empty("unreachable",work));}
        return Ok(Outcome{status:"ok",work:work,points:g.points,splices:[],length:g.total});
    }
    var run:Run=initial(g,scan.tests);
    for w in scan.ranges {
        if run.status=="" {
            let local=guide.between(g,w.lo,w.hi);
            let choice=repair(local,solids,run.work.tests,o);
            run=splice(g,o,w,choice,run);
        }
    }
    return output(g,o,run);
}
pub fn guideVisibility(points:List<p.UV>,obstacles:List<List<p.UV>>,o:Options)->Result<Outcome,String> {
    if !valid(points,obstacles,o) {return Err("Guide detours need finite pins, convex obstacles, and bounded clearance");}
    let g=guide.prepare(points,"Guide detours need nonzero spans within the station range")?;
    let scan=prepare(o.reserved.concat(obstacles),o.maxTests);
    let exhausted=empty("budget",s.Work{pairs:0,tests:o.maxTests});
    if scan.status=="budget" {return Ok(exhausted);}
    if scan.status!="" {return Err(scan.status);}
    let hit=pins(g,scan,o.maxTests);
    if hit.tests>o.maxTests {return Ok(exhausted);}
    if hit.blocked {return Ok(empty("blocked-pin",s.Work{pairs:0,tests:hit.tests}));}
    return route(g,scan.solids,windows(g,scan.solids,hit.tests,o),o);
}
