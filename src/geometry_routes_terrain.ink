module Studio.GeometryRoutesTerrain;
import "geometry_routes.ink" as g;
import "geometry_routes_sampler.ink" as s;
import "geometry_routes_search.ink" as graph;
import "geometry_routes_refine.ink" as fit;
import "geometry_profile.ink" as p;
import "geometry_spatial.ink" as box;
import "rig.ink" as v;

record Work {cells:f64,visits:u32,samples:u32,}
record Outcome {status:String,reason:String,work:Work,route:Option<g.Route>,cost:Option<f64>,gridPoints:Option<u32>,}
pub fn defaults(bounds:box.Box,cell:f64)->graph.Options {
    let limits=s.Limits{..s.defaults(cell/3f64),maxSamples:3000000};
    return graph.Options{bounds:bounds,cell:cell,limits:limits,turnCost:0f64,lookAhead:16,maxCells:50000,maxVisits:180000};
}
fn stopped(work:Work,status:String)->Outcome {
    let budget=status=="cells"||status=="visits"||status=="samples"||status=="points";
    return Outcome{status:if budget {"budget"} else {status},reason:if budget {status} else {""},
        work:work,route:None,cost:None,gridPoints:None};
}
fn done(work:Work,status:String,result:fit.Fit)->Result<Outcome,String> {
    if status!="ok" {return Ok(stopped(work,status));}
    let route=g.polyline(result.points,v.point(0f64,1f64,0f64));
    if route.error!=0 {return Err("Route segments need distinct points and finite length");}
    return Ok(Outcome{status:"ok",reason:"",work:work,route:Some(route),cost:Some(result.cost),gridPoints:Some(length(result.raw))});
}
record Run {search:graph.Search,active:Bool,plan:fit.Fit,sampler:s.Sampler,task:graph.Link,status:String,}
fn refining(q:graph.Search,plan:fit.Fit,sampler:s.Sampler)->Run {
    let stop=plan.status=="ok" || plan.status=="unreachable" || plan.status=="points";
    return Run{search:q,active:false,plan:plan,sampler:sampler,task:fit.edge(plan),status:if stop {plan.status} else {""}};
}
fn next(w:graph.World,search:graph.Search,sampler:s.Sampler)->Run {
    let q=graph.request(w,search);
    if q.status=="ok" {
        let points=graph.trace(w,q.nodes.freeze());
        let released=graph.Search{..q,nodes:Buffer.empty()};
        return refining(released,fit.start(points,w.grid.o),sampler);
    }
    let blank=fit.start([],w.grid.o);
    let status=if q.status=="edge" {""} else {q.status};
    let task=q.pending.at_or(0,graph.noLink());
    return Run{search:graph.Search{..q,status:status},active:true,plan:blank,sampler:sampler,task:task,status:status};
}
fn reply(w:graph.World,edge:s.Evaluation,run:Run)->Run {
    if edge.sampler.issue!="" {return Run{..run,sampler:edge.sampler,status:edge.sampler.issue};}
    if run.active {return next(w,graph.take(w,run.search,run.task,edge.cost),edge.sampler);}
    return refining(run.search,fit.consume(run.plan,w.grid.o,edge.cost),edge.sampler);
}
fn outcome(g0:graph.Grid,r:Run)->Result<Outcome,String> {
    if r.sampler.issue!="" && r.sampler.issue!="samples" {return Err(r.sampler.issue);}
    let work=Work{cells:g0.count,visits:r.search.visits,samples:r.sampler.samples};
    return done(work,r.status,r.plan);
}
fn project(g0:graph.Grid,height:fn(f64,f64)->f64)->graph.World {
    let vertices=p.indices(quot_or(g0.source,9,0)).map(fn(i)=>graph.coordinate(g0,i));
    return graph.world(g0,vertices.map(fn(q)=>height(q.x,q.z)));
}
fn checkPin(g0:graph.Grid,probe:s.Evaluation)->Result<Outcome,String> {
    if probe.sampler.issue!="" && probe.sampler.issue!="samples" {return Err(probe.sampler.issue);}
    let reason=if probe.sampler.issue=="samples" {"samples"} else {"blocked-pin"};
    return Ok(stopped(Work{cells:g0.count,visits:0,samples:probe.sampler.samples},reason));
}
// Keep the callbacks outside the queue and the simplifier. Each request
// carries a single world-space observation through both stages.
record Cursor {run:Run,query:s.Query,step:s.Integral,index:u32,point:v.Point,}
fn ask(run:Run)->Cursor {
    let q=s.plan(run.sampler,run.task.a,run.task.b);
    return Cursor{run:run,query:q,step:q.initial,index:0,point:q.line.start};
}
fn observe(w:graph.World,ground:f64,surface:s.Surface,c:Cursor)->Cursor {
    let q=c.query;
    let step=if q.steps==0 {c.step} else {s.advance(q.line,c.index,c.step,c.point.y,ground,surface)};
    let i=c.index+1;
    if step.blocked || i>=q.steps {return ask(reply(w,s.finish(q,step),c.run));}
    return Cursor{..c,step:step,index:i,point:s.between(q.line,i)};
}
pub fn terrain(start:v.Point,end:v.Point,o:graph.Options,height:fn(f64,f64)->f64,field:fn(v.Point)->s.Surface)->Result<Outcome,String> {
    let g0=graph.dimensions(start,end,o)?;
    if g0.source==0 {return Ok(stopped(Work{cells:g0.count,visits:0,samples:0},"cells"));}
    let a=s.pin(s.terrainSampler(o.limits),start,height,field);
    if !is_finite(a.cost) {return checkPin(g0,a);}
    let b=s.pin(a.sampler,end,height,field);
    if !is_finite(b.cost) {return checkPin(g0,b);}
    let w=project(g0,height);
    let initial=ask(next(w,graph.start(w),b.sampler));
    let result=repeat_until(o.limits.maxSamples+20*o.maxVisits+64,initial,fn(q)=>q.run.status!="",
        fn(i)=>fn(q)=>observe(w,height(q.point.x,q.point.z),field(q.point),q));
    return outcome(g0,result.run);
}
