module Studio.GeometryRoutesVolume;
import "geometry_routes_prisms.ink" as prism;
import "geometry_routes_prism_graph.ink" as graph;
import "geometry_routes_elevation.ink" as e;
import "geometry_routes_frontier.ink" as f;
import "geometry_routes_sight.ink" as s;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as m;
import "rig.ink" as v;

record Probe {active:Bool,point:v.Point,a:v.Point,b:v.Point,tick:f64,steps:f64,}
record Run {net:graph.Network,front:f.Queue,phase:String,index:u32,cursor:u32,entry:u32,cost:f64,
    probe:Probe,work:s.Work,status:String,issue:String,}
fn idle()->Probe {
    return Probe{active:false,point:v.zero(),a:v.zero(),b:v.zero(),tick:0f64,steps:0f64};
}
fn begin(d:prism.Program)->Run {
    return Run{net:graph.pins(d.start,d.end),front:f.initial([]),phase:"start",index:0,cursor:0,entry:0,cost:0f64,
        probe:idle(),work:s.Work{pairs:0,tests:d.tests},status:d.status,issue:""};
}
fn stop(run:Run,status:String)->Run {return Run{..run,status:status};}
fn phase(run:Run,name:String)->Run {return Run{..run,phase:name,index:0,cursor:0};}
fn tests(run:Run,n:u32)->Run {return Run{..run,work:s.Work{..run.work,tests:n}};}
fn tunnel(d:prism.Program,i:u32)->prism.Tunnel {
    let blank=prism.Tunnel{index:0,path:[],bypass:[],direction:"",spans:[],length:0f64};
    return d.tunnels.at_or(i,blank);
}
fn skipLink(run:Run)->Run {return Run{..run,index:run.index+1,cursor:0,phase:"link"};}
fn afterPin(d:prism.Program,q:v.Point,ok:Bool,run:Run)->Run {
    if !ok {return stop(run,"blocked-pin");}
    let hit=prism.blockedPin(d,q,run.work.tests);
    let next=tests(run,hit.tests);
    if hit.tests>d.o.profile.maxTests {return stop(next,"budget");}
    if hit.blocked {return stop(next,"blocked-pin");}
    if next.phase=="start" {return phase(next,"end");}
    if m.dist(d.start,d.end)>d.o.maxLength+1e-9f64 {return stop(next,"unreachable");}
    return phase(next,"direct");
}
fn afterAdd(d:prism.Program,id:u32,run:Run)->Run {
    if run.phase=="enter" {return Run{..run,entry:id,phase:"leave"};}
    if run.phase=="leave" {
        let arc=tunnel(d,run.index);
        let first=run.entry;
        return skipLink(Run{..run,net:graph.link(run.net,first,id,arc)});
    }
    if run.phase=="waypoints" {return Run{..run,index:run.index+1};}
    if run.cursor+1<length(d.heights) {return Run{..run,cursor:run.cursor+1};}
    return Run{..run,index:run.index+1,cursor:0};
}
fn add(d:prism.Program,q:v.Point,ok:Bool,run:Run)->Run {
    if !ok {return afterAdd(d,graph.missing(),run);}
    let id=run.net.points.len();
    if id>=d.o.profile.maxVertices {return stop(run,"budget");}
    return afterAdd(d,id,Run{..run,net:graph.insert(q,run.net)});
}
fn pairResult(run:Run,ok:Bool)->Run {
    let target=run.front.target;
    let cost=run.cost;
    let front=if ok {f.relax(run.front,target,cost,0)} else {run.front};
    return Run{..run,front:f.skip(front)};
}
fn settle(d:prism.Program,q:v.Point,ok:Bool,run:Run)->Run {
    if run.phase=="start" || run.phase=="end" {return afterPin(d,q,ok,run);}
    if run.phase=="direct" {return if ok {stop(run,"direct")} else {phase(run,"link")};}
    if run.phase=="pair" {return pairResult(run,ok);}
    if run.phase=="span" {
        if !ok {return skipLink(run);}
        if run.cursor+1==length(tunnel(d,run.index).spans) {return Run{..run,phase:"enter"};}
        return Run{..run,cursor:run.cursor+1};
    }
    return add(d,q,ok,run);
}

// A floor probe is issued at every candidate pin and at both ends of
// every admissible span. Only completed probes can advance the graph.
fn request(d:prism.Program,probe:Probe,run:Run)->Run {
    let n=run.work.tests+1;
    let state=tests(run,n);
    if n>d.o.profile.maxTests {return stop(state,"budget");}
    return Run{..state,probe:probe};
}
fn observe(d:prism.Program,height:f64,run:Run)->Run {
    if is_nan(height) {return Run{..run,status:"error",issue:"A prism route floor must return an elevation"};}
    let q=run.probe;
    let ok=q.point.y>=height-1e-9f64;
    if ok && q.tick<q.steps {
        let tick=q.tick+1f64;
        let pt=m.lerp(q.a,q.b,tick/q.steps);
        return request(d,Probe{..q,point:pt,tick:tick},run);
    }
    return settle(d,q.point,ok,Run{..run,probe:idle()});
}
fn checkPoint(d:prism.Program,pt:v.Point,run:Run)->Run {
    if !d.floor {return settle(d,pt,true,run);}
    return request(d,Probe{..idle(),active:true,point:pt},run);
}
fn candidate(d:prism.Program,q:v.Point,run:Run)->Run {
    let id=graph.existing(run.net.buckets.get_or(graph.key(q),[]),q);
    if id!=graph.missing() {return afterAdd(d,id,run);}
    if !prism.within(q,d.o.profile) || m.dist(d.start,q)+m.dist(q,d.end)>d.o.maxLength+1e-9f64 {
        return afterAdd(d,graph.missing(),run);
    }
    return checkPoint(d,q,run);
}
fn permits(d:prism.Program,a:v.Point,b:v.Point,len:f64,bypass:List<u32>,run:Run)->Run {
    let check=prism.blocked(d,a,b,bypass,run.work.tests);
    let state=Run{..run,work:s.Work{pairs:run.work.pairs+1,tests:check.tests}};
    if check.tests>d.o.profile.maxTests {return stop(state,"budget");}
    if check.blocked || !d.floor {return settle(d,a,!check.blocked,state);}
    let probe=Probe{active:true,point:a,a:a,b:b,tick:0f64,steps:ceil(len/d.o.spacing)};
    return request(d,probe,state);
}
fn checkLink(d:prism.Program,t:prism.Tunnel,run:Run)->Run {
    if !prism.reachable(d,t) {return skipLink(run);}
    let a=prism.blockedPin(d,prism.first(t.path),run.work.tests);
    if a.tests>d.o.profile.maxTests {return stop(tests(run,a.tests),"budget");}
    if a.blocked {return skipLink(tests(run,a.tests));}
    let b=prism.blockedPin(d,prism.last(t.path),a.tests);
    if b.tests>d.o.profile.maxTests {return stop(tests(run,b.tests),"budget");}
    if b.blocked {return skipLink(tests(run,b.tests));}
    return tests(Run{..run,phase:"span",cursor:0},b.tests);
}
fn linkStep(d:prism.Program,run:Run)->Run {
    if run.index==length(d.tunnels) {return phase(run,"waypoints");}
    let x=tunnel(d,run.index);
    if run.phase=="link" {return checkLink(d,x,run);}
    if run.phase=="enter" {return candidate(d,prism.first(x.path),run);}
    if run.phase=="leave" {return candidate(d,prism.last(x.path),run);}
    let j=run.cursor;
    return permits(d,prism.point(x.path,j),prism.point(x.path,j+1),x.spans.at_or(j,0f64),x.bypass,run);
}
fn sites(d:prism.Program,run:Run)->Run {
    if run.phase=="waypoints" {
        if run.index==length(d.o.waypoints) {return phase(run,"sites");}
        return candidate(d,prism.point(d.o.waypoints,run.index),run);
    }
    if run.index==length(d.sites) {
        let search=graph.start(run.net,d.end);
        return Run{..run,net:search.net,front:search.front,phase:"expand"};
    }
    let location=s.point(p.get(d.sites,run.index),d.heights.at_or(run.cursor,0f64));
    return candidate(d,location,run);
}
fn expand(run:Run)->Run {
    let n=run.net.points.len();
    let front=f.select(run.front,n);
    let next=Run{..run,front:front,phase:"pair"};
    if next.front.current==n {return stop(next,"unreachable");}
    return if next.front.current==1 {stop(next,"ok")} else {next};
}
fn pair(d:prism.Program,run:Run)->Run {
    let i=run.front.current;
    let j=run.front.target;
    if j>=run.net.points.len() {
        let front=graph.relaxLinks(run.net.arcs,d.o.maxLength,run.front);
        return Run{..run,front:front,phase:"expand"};
    }
    let node=run.front.marks.at_or(j,f.blank());
    if node.visited || (i==0 && j==1) {return pairResult(run,false);}
    let a=run.net.points.at_or(i,v.zero());
    let b=run.net.points.at_or(j,v.zero());
    let length0=m.dist(a,b);
    let cost=run.front.cost+length0;
    if cost>=node.cost || cost+node.guess>d.o.maxLength+1e-9f64 {return pairResult(run,false);}
    return permits(d,a,b,length0,[],Run{..run,cost:cost});
}
fn step(d:prism.Program,floor0:f64,run:Run)->Run {
    if run.probe.active {return observe(d,floor0,run);}
    if run.phase=="start" {return checkPoint(d,d.start,run);}
    if run.phase=="end" {return checkPoint(d,d.end,run);}
    if run.phase=="direct" {return permits(d,d.start,d.end,m.dist(d.start,d.end),[],run);}
    if run.phase=="waypoints" || run.phase=="sites" {return sites(d,run);}
    if run.phase=="expand" {return expand(run);}
    if run.phase=="pair" {return pair(d,run);}
    return linkStep(d,run);
}
fn limit0(d:prism.Program)->u32 {
    // One proposal per ordered pair, one attempt per candidate point,
    // at most 17 link spans and two endpoints, one observation per test.
    let n=d.o.profile.maxVertices;
    return 12+n*(n+1)+length(d.sites)*length(d.heights)+length(d.o.waypoints)+20*length(d.tunnels)+d.o.profile.maxTests;
}
fn result(d:prism.Program,run:Run)->Result<s.Found,String> {
    if run.issue!="" {return Err(run.issue);}
    if run.status=="ok" {return Ok(graph.reconstruct(run.net,run.front,run.work));}
    if run.status=="direct" {return Ok(s.Found{status:"ok",points:[d.start,d.end],work:run.work,links:[]});}
    if run.status=="" {return Err("Prism traversal exceeded its finite graph bound");}
    return Ok(s.result(run.status,run.work));
}
fn solve(d:prism.Program,floor0:fn(f64,f64)->f64)->Result<s.Found,String> {
    let outcome=repeat_until(limit0(d),begin(d),fn(w)=>w.status!="",
        fn(i)=>fn(w)=>step(d,if w.probe.active {floor0(w.probe.point.x,w.probe.point.z)} else {0f64},w));
    return result(d,outcome);
}
pub fn prismVisibility(a:v.Point,b:v.Point,prisms:List<e.Prism>,o:prism.Options)->Result<s.Found,String> {
    let d=prism.prepare(a,b,prisms,o,false)?;
    return solve(d,fn(x,z)=>0f64);
}
pub fn aboveFloor(a:v.Point,b:v.Point,prisms:List<e.Prism>,o:prism.Options,floor0:fn(f64,f64)->f64)->Result<s.Found,String> {
    let d=prism.prepare(a,b,prisms,o,true)?;
    return solve(d,floor0);
}
