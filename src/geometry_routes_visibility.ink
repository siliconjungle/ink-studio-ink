module Studio.GeometryRoutesVisibility;
import "geometry_routes.ink" as r;
import "geometry_routes_sight.ink" as s;
import "geometry_routes_frontier.ink" as f;
import "geometry_routes_obstacles.ink" as obs;
import "geometry_routes_convex.ink" as cv;
import "geometry_profile.ink" as p;
import "rig.ink" as v;
import "js_math.ink" as js;

record Outcome {status:String,route:r.Route,links:List<s.Crossing>,work:s.Work,}
record Test {kind:String,a:u32,b:u32,cost:f64,tunnel:u32,leg:u32,}
record Probe {point:p.UV,stage:u32,tick:f64,steps:f64,}
record Run {front:f.Queue,access:Buffer<u32>,work:s.Work,phase:String,task:Test,probe:Probe,status:String,issue:String,}
fn task(kind:String,a:u32,b:u32)->Test {return Test{kind:kind,a:a,b:b,cost:0f64,tunnel:0,leg:0};}
fn probe()->Probe {return Probe{point:p.uv(0f64,0f64),stage:0,tick:0f64,steps:0f64};}
fn start(d:s.Program)->Run {
    let last=p.get(d.points,1);
    let guesses=d.points.take(d.size).map(fn(q)=>obs.span(q,last));
    return Run{front:f.initial(guesses),access:buffer_fill(length(d.points),0),work:s.zero(),
        phase:"pin",task:task("pin",0,0),probe:probe(),status:"",issue:""};
}
fn stop(run:Run,status:String)->Run {return Run{..run,status:status};}
fn next(run:Run)->Run {return Run{..run,phase:"pair",front:f.skip(run.front)};}
fn relax(run:Run,cost:f64,link:u32)->Run {
    let target=run.front.target;
    let front=f.relax(run.front,target,cost,link);
    return Run{..run,phase:"pair",front:f.skip(front)};
}
fn leg(run:Run,link:s.Arc,index:u32,cost:f64)->Run {
    let test=Test{..run.task,a:link.path.at_or(index-1,0),b:link.path.at_or(index,0),leg:index,cost:cost};
    return Run{..run,phase:"edge",task:test};
}
fn tunnel(d:s.Program,run:Run)->Run {
    let arc=d.arcs.at_or(run.task.tunnel-1,f.arc());
    let cost=run.front.cost+arc.length;
    let best=run.front.marks.at_or(run.front.target,f.blank());
    if cost>=best.cost {return next(run);}
    return leg(run,arc,1,cost);
}
// A bent link competes with an ordinary direct edge. Failed shortcuts
// fall back to individual link spans, each with the same bypass set.
fn settle(d:s.Program,run:Run,open:Bool)->Run {
    let t=run.task;
    if t.kind=="direct" {
        return if open {stop(run,"direct")} else {Run{..run,phase:"expand"}};
    }
    if t.leg==0 {
        if open {return relax(run,t.cost,0);}
        return if t.tunnel==0 {next(run)} else {tunnel(d,run)};
    }
    if !open {return next(run);}
    let link=d.arcs.at_or(t.tunnel-1,f.arc());
    if t.leg+1<length(link.path) {return leg(run,link,t.leg+1,t.cost);}
    return relax(run,t.cost,t.tunnel);
}
fn expand(d:s.Program,run:Run)->Run {
    let front=f.select(run.front,d.size);
    let state=Run{..run,front:front,phase:"pair"};
    if state.front.current==d.size {return stop(state,"unreachable");}
    return if state.front.current==1 {stop(state,"ok")} else {state};
}
fn linked(arcs:List<s.Arc>,a:u32,b:u32)->u32 {
    var found:u32=0;
    var i:u32=1;
    for arc in arcs {
        if arc.from==a && arc.to==b {found=i;}
        i=i+1;
    }
    return found;
}
fn propose(d:s.Program,run:Run)->Run {
    let a=run.front.current;
    let b=run.front.target;
    if b>=d.size {return expand(d,run);}
    let node=run.front.marks.at_or(b,f.blank());
    if node.visited {return next(run);}
    let cost=run.front.cost+obs.span(p.get(d.points,a),p.get(d.points,b));
    if cost>=node.cost {return next(run);}
    let index=linked(d.arcs,a,b);
    let candidate=Test{kind:"pair",a:a,b:b,cost:cost,tunnel:index,leg:0};
    let state=Run{..run,task:candidate,phase:"edge"};
    if index>0 && length(d.arcs.at_or(index-1,f.arc()).path)==2 {return tunnel(d,state);}
    return state;
}
fn pin(d:s.Program,run:Run,open:Bool)->Run {
    if !open {return stop(run,"blocked-pin");}
    let i=run.task.a;
    let result=obs.anyInside(p.get(d.points,i),d.polygons,run.work.tests,d.maxTests);
    let state=Run{..run,work:s.Work{..run.work,tests:result.tests}};
    if result.tests>d.maxTests {return stop(state,"budget");}
    if result.blocked {return stop(state,"blocked-pin");}
    if i==0 {return Run{..state,phase:"pin",task:task("pin",1,1)};}
    return Run{..state,phase:"edge",task:task("direct",0,1)};
}

// Endpoint probes are cached by vertex identity. Interior probes are
// charged for each traversal, including the reverse direction.
fn request(d:s.Program,run:Run,query:Probe)->Run {
    let tests=run.work.tests+1;
    let state=Run{..run,phase:"observe",probe:query,work:s.Work{..run.work,tests:tests}};
    return if tests>d.maxTests {stop(state,"budget")} else {state};
}
fn domain(d:s.Program,run:Run,tick:f64,steps:f64)->Run {
    let a=run.task.a;
    let b=run.task.b;
    let first=run.access.at_or(a,0);
    let last=run.access.at_or(b,0);
    let start0=p.get(d.points,a);
    let end=p.get(d.points,b);
    let q=Probe{point:start0,stage:0,tick:tick,steps:steps};
    if first==0 {return request(d,run,q);}
    if first==1 {return settle(d,run,false);}
    if last==0 {return request(d,run,Probe{..q,point:end,stage:1});}
    if last==1 {return settle(d,run,false);}
    if tick>=steps {return settle(d,run,true);}
    return request(d,run,Probe{..q,point:cv.mix(start0,end,tick/steps),stage:2});
}
fn samplePin(d:s.Program,run:Run)->Run {
    if !d.sample {return pin(d,run,true);}
    let q=Probe{..probe(),point:p.get(d.points,run.task.a)};
    return request(d,run,q);
}
fn observe(d:s.Program,value:f64,run:Run)->Run {
    if is_nan(value) {return Run{..run,status:"error",issue:"A clearance field must return a signed distance"};}
    let ok=value>=d.domain.minClearance;
    let probe0=run.probe;
    if probe0.stage==2 {
        if !ok {return settle(d,run,false);}
        return domain(d,run,probe0.tick+1f64,probe0.steps);
    }
    let index=if probe0.stage==0 {run.task.a} else {run.task.b};
    let updated=Run{..run,access:run.access.set(index,if ok {2} else {1})};
    if updated.task.kind=="pin" {return pin(d,updated,ok);}
    return domain(d,updated,probe0.tick,probe0.steps);
}
fn geometric(d:s.Program,a:p.UV,b:p.UV,t:Test,prior:u32)->obs.Hit {
    let bypass:List<u32>=if t.leg==0 {[]} else {d.arcs.at_or(t.tunnel-1,f.arc()).bypass};
    let result=obs.blocked(a,b,d.polygons,bypass,prior,d.maxTests);
    if result.tests>d.maxTests || result.blocked || obs.near(a,b) {return result;}
    return s.allowed(a,b,d.rule,result.tests,d.maxTests);
}
fn edge(d:s.Program,run:Run)->Run {
    let a=p.get(d.points,run.task.a);
    let b=p.get(d.points,run.task.b);
    let check=geometric(d,a,b,run.task,run.work.tests);
    let updated=Run{..run,work:s.Work{pairs:run.work.pairs+1,tests:check.tests}};
    if check.tests>d.maxTests {return stop(updated,"budget");}
    if check.blocked || !d.sample {return settle(d,updated,!check.blocked);}
    let len=if obs.near(a,b) {0f64} else {obs.span(a,b)};
    return domain(d,updated,1f64,ceil(len/d.domain.spacing));
}
fn step(d:s.Program,value:f64,run:Run)->Run {
    if run.phase=="observe" {return observe(d,value,run);}
    if run.phase=="pin" {return samplePin(d,run);}
    if run.phase=="edge" {return edge(d,run);}
    if run.phase=="expand" {return expand(d,run);}
    return propose(d,run);
}
fn limit0(d:s.Program)->u32 {
    // At most one proposal and one ordinary edge per ordered pair,
    // one observation per charged query and two directions per link.
    return 8+2*d.size*d.size+d.size+d.maxTests+17*length(d.arcs);
}
fn finish(d:s.Program,run:Run)->Result<s.Found,String> {
    if run.issue!="" {return Err(run.issue);}
    if run.status=="direct" {return Ok(s.Found{status:"ok",points:[d.start,d.end],links:[],work:run.work});}
    if run.status=="ok" {return Ok(f.reconstruct(d,run.front,run.work));}
    if run.status=="" {return Err("Visibility traversal exceeded its finite graph bound");}
    return Ok(s.result(run.status,run.work));
}
fn solve(d:s.Program,clearance:fn(f64,f64)->f64)->Result<s.Found,String> {
    let run=repeat_until(limit0(d),start(d),fn(state)=>state.status!="",
        fn(i)=>fn(state)=>step(d,if state.phase=="observe" {clearance(state.probe.point.x,state.probe.point.y)} else {0f64},state));
    return finish(d,run);
}
fn find(start0:v.Point,end:v.Point,obstacles:List<List<p.UV>>,o:s.Options,rule:s.Rule)->Result<s.Found,String> {
    let d=s.program(start0,end,obstacles,o,None,rule)?;
    return solve(d,fn(x,z)=>0f64);
}
fn wrap(found:s.Found)->Result<Outcome,String> {
    let path=if found.status=="ok" {r.polyline(found.points,r.upward())} else {r.invalid(1)};
    if found.status=="ok" && path.error!=0 {return Err("Route segments need distinct points and finite length");}
    return Ok(Outcome{status:found.status,route:path,work:found.work,links:found.links});
}
pub fn visibility(a:v.Point,b:v.Point,obstacles:List<List<p.UV>>,o:s.Options)->Result<Outcome,String> {
    let found=find(a,b,obstacles,o,s.open())?;
    return wrap(found);
}
pub fn visibilityIn(a:v.Point,b:v.Point,obstacles:List<List<p.UV>>,o:s.Options,domain0:s.Domain,
        clearance:fn(f64,f64)->f64)->Result<Outcome,String> {
    let data=s.program(a,b,obstacles,o,Some(domain0),s.open())?;
    let found=solve(data,clearance)?;
    return wrap(found);
}
