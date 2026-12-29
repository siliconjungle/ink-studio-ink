module Studio.GeometryRoutesProjection;
import "geometry_routes_elevation.ink" as e;
import "geometry_routes_guide.ink" as guide;
import "geometry_routes_convex.ink" as cv;
import "geometry_routes_obstacles.ink" as obs;
import "geometry_profile.ink" as p;

record Crossing {prism:u32,from:f64,to:f64,}
record Projection {crossings:List<Crossing>,barriers:List<e.Barrier>,tests:u32,status:String,}
record Set {spans:List<cv.Span>,tests:u32,}
fn pin(q:p.UV,y:f64,prism:e.Prism,ring:cv.Ring,tests:u32,limit0:u32)->obs.Hit {
    if y<=prism.min+1e-9f64 || y>=prism.max-1e-9f64 || !cv.bounded(q,ring.box) {return obs.hit(false,tests);}
    return obs.convexHit(q,q,ring.edges,tests,limit0);
}
fn crossings(g:guide.Guide,ring:cv.Ring,prior:u32,limit0:u32)->Set {
    var spans:Buffer<cv.Span>=Buffer.empty();
    var tests:u32=prior;
    for leg in g.legs {
        if tests<=limit0 {
            let hit=guide.clip(leg,ring,tests,limit0);
            tests=hit.tests;
            let n=spans.len();
            if cv.intersects(hit.span) {
                if n==0 {spans=spans.push(hit.span);}
                else {
                    let prev=spans.at_or(n-1,cv.miss());
                    if hit.span.lo-prev.hi<=1e-9f64 {spans=spans.set(n-1,cv.Span{..prev,hi:hit.span.hi});}
                    else {spans=spans.push(hit.span);}
                }
            }
        }
    }
    return Set{spans:spans.freeze(),tests:tests};
}

// Preserve the original prism identifiers for reporting. Only the station
// search merges overlapping spans with the same elevation interval.
record Group {low:f64,high:f64,items:List<cv.Span>,}
record State {groups:Buffer<Group>,all:Buffer<Crossing>,tests:u32,status:String,}
fn merge(groups:Buffer<Group>,prism:e.Prism,spans:List<cv.Span>)->Buffer<Group> {
    let n=groups.len();
    let empty=Group{low:prism.min,high:prism.max,items:spans};
    var id:u32=n;
    for i in p.indices(n) {
        let band=groups.at_or(i,empty);
        if band.low==prism.min && band.high==prism.max {id=i;}
    }
    if id==n {return groups.push(empty);}
    let prior=groups.at_or(id,empty);
    return groups.set(id,Group{..prior,items:prior.items.concat(spans)});
}
fn barriers(groups:List<Group>)->List<e.Barrier> {
    var out:Buffer<e.Barrier>=Buffer.empty();
    for group in groups {
        for span in guide.merge(group.items) {
            out=out.push(e.Barrier{from:span.lo,to:span.hi,min:group.low,max:group.high});
        }
    }
    return out.freeze();
}
fn stop(s:State,tests:u32,status:String)->State {return State{..s,tests:tests,status:status};}
fn projectOne(g:guide.Guide,index:u32,prism:e.Prism,ring:cv.Ring,o:e.Options,s:State)->State {
    let found=crossings(g,ring,s.tests,o.maxTests);
    if found.tests>o.maxTests {return stop(s,found.tests,"budget");}
    var all:Buffer<Crossing>=s.all;
    for span in found.spans {all=all.push(Crossing{prism:index,from:span.lo,to:span.hi});}
    let use=length(found.spans)>0 && prism.min<o.maxHeight && prism.max>o.minHeight;
    let groups=if use {merge(s.groups,prism,found.spans)} else {s.groups};
    return State{groups:groups,all:all,tests:found.tests,status:""};
}
fn scan(g:guide.Guide,a:f64,b:f64,index:u32,prism:e.Prism,o:e.Options,s:State)->State {
    if !e.valid(prism) {return State{..s,status:"Guide elevations need convex footprints and positive height intervals"};}
    let shape=cv.convexRing(prism.ring,o.maxTests-s.tests);
    let tests=s.tests+shape.tests;
    if shape.issue!="" {return stop(s,tests,shape.issue);}
    let first=pin(guide.first(g.points),a,prism,shape.ring,tests,o.maxTests);
    if first.tests>o.maxTests {return stop(s,first.tests,"budget");}
    if first.blocked {return stop(s,first.tests,"blocked-pin");}
    let last=pin(guide.last(g.points),b,prism,shape.ring,first.tests,o.maxTests);
    if last.tests>o.maxTests {return stop(s,last.tests,"budget");}
    if last.blocked {return stop(s,last.tests,"blocked-pin");}
    return projectOne(g,index,prism,shape.ring,o,State{..s,tests:last.tests});
}
fn project(g:guide.Guide,a:f64,b:f64,prisms:List<e.Prism>,o:e.Options)->Projection {
    var state:State=State{groups:Buffer.empty(),all:Buffer.empty(),tests:0,status:""};
    var i:u32=0;
    for prism in prisms {
        if state.status=="" {state=scan(g,a,b,i,prism,o,state);}
        i=i+1;
    }
    if state.status!="" {return Projection{crossings:[],barriers:[],tests:state.tests,status:state.status};}
    let walls=barriers(state.groups.freeze());
    let status=if state.tests>=o.maxTests || length(walls)>500 {"budget"} else {""};
    return Projection{crossings:state.all.freeze(),barriers:walls,tests:state.tests,status:status};
}
