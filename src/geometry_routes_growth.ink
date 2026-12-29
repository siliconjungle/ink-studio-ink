module Studio.GeometryRoutesGrowth;
import "geometry_routes_crossings.ink" as cross;
import "geometry_routes_strips.ink" as strip;
import "geometry_routes_tensor.ink" as tensor;
import "geometry_routes_hull.ink" as hull;
import "geometry_routes.ink" as route;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "portauthor_records.ink" as records;
import "std:binary64_decimal" as digits;
import "noise.ink" as noise;
import "js_math.ink" as js;
import "rig.ink" as v;

// Callers can combine terrain and directional fields into one pure
// sampler. Only costs of passable proposals consume a random draw.
record Surface {height:f64,mask:Bool,cost:f64,major:Option<p.UV>,}
record Seed {point:p.UV,angle:f64,}
record Options {
    bounds:p.Span,step:f64,maxSlope:f64,seed:f64,branchChance:f64,branchAngle:f64,
    snap:f64,maxAge:u32,maxSegments:u32,maxChecks:u32,
}
record Road {id:String,a:u32,b:u32,route:route.Route,}
record Work {checks:u32,agents:u32,}
record Outcome {status:String,points:List<v.Point>,edges:List<Road>,work:Work,}
pub fn open()->Surface {return Surface{height:0f64,mask:true,cost:0f64,major:None};}
pub fn defaults(bounds:p.Span,step:f64)->Options {
    return Options{bounds:bounds,step:step,maxSlope:1f64,seed:0f64,branchChance:0.16f64,branchAngle:1.5707963267948966f64,
        snap:step*0.55f64,maxAge:30,maxSegments:1600,maxChecks:2500000};
}
fn valid(o:Options)->Bool {
    return tensor.positive(o.step) && is_finite(o.snap) && o.snap>=0f64 && o.snap<=o.step && o.maxSlope>=0f64 &&
        m.abs(o.seed)<=9007199254740991f64 && o.seed==floor(o.seed) && is_finite(o.branchAngle) &&
        o.branchChance>=0f64 && o.branchChance<=1f64 && o.maxAge>=1 && o.maxAge<=4096 && o.maxSegments>=1 &&
        o.maxSegments<=16000 && o.maxChecks>=1 && o.maxChecks<=30000000;
}
record Program {roots:List<Seed>,o:Options,seed:u32,limit0:u32,issue:String,}
fn prepare(roots:List<Seed>,o:Options)->Program {
    let ok=length(roots)>=1 && length(roots)<=2048 && valid(o);
    let invalid=if ok {""} else {"Road agents need seeds, terrain controls and bounded work"};
    let issue=if ok && !tensor.domain(o.bounds) {tensor.domainIssue()} else {invalid};
    let raw=m.unsigned(records.hashText("growing-streets",Some(o.seed)));
    // Each accepted edge can enqueue at most two agents. One agent
    // tries seven headings and one snapped endpoint, with five probes each.
    let budget=if ok {length(roots)+(length(roots)+o.maxSegments*2)*41} else {0};
    return Program{roots:roots,o:o,seed:if raw==0 {1} else {raw},limit0:budget,issue:issue};
}
fn dice(program:Program,draw:u32)->f64 {return noise.fraction(noise.random_word(program.seed,draw));}
fn heading(angle:f64)->p.UV {return p.uv(js.cos(angle),js.sin(angle));}
fn turn(slot:u32)->f64 {
    return [0f64,0.32f64,-0.32f64,0.63f64,-0.63f64,0.98f64,-0.98f64].at_or(slot,0f64);
}
record Proposal {angle:f64,target:p.UV,hit:Option<cross.Hit>,height:f64,cost:f64,}
record Control {
    phase:String,at:p.UV,index:u32,draw:u32,agents:u32,actor:cross.Agent,origin:v.Point,bias:Option<p.UV>,
    slot:u32,probe:u32,trial:Proposal,best:Option<Proposal>,score:f64,snap:u32,issue:String,status:String,
}
record Run {graph:cross.Graph,c:Control,}
fn state(graph:cross.Graph,c:Control)->Run {return Run{graph:graph,c:c};}
fn stop(g:cross.Graph,c:Control,status:String)->Run {return state(g,Control{..c,status:status});}
fn fail(g:cross.Graph,c:Control,why:String)->Run {return state(g,Control{..c,issue:why});}
fn root(program:Program,i:u32)->Seed {return program.roots.at_or(i,Seed{point:p.uv(0f64,0f64),angle:0f64});}
fn start(program:Program)->Run {
    let at=root(program,0).point;
    let trial=Proposal{angle:0f64,target:at,hit:None,height:0f64,cost:0f64};
    let c=Control{phase:"root",at:at,index:0,draw:0,agents:0,actor:cross.agent(0,0f64,0),origin:v.zero(),bias:None,
        slot:0,probe:0,trial:trial,best:None,score:js.infinity(),snap:0,issue:program.issue,status:""};
    return state(cross.empty(),c);
}
fn next(g:cross.Graph,c:Control,o:Options)->Run {
    if c.agents>=g.agents.len() {return stop(g,c,"ok");}
    if g.edges.len()>=o.maxSegments {return stop(g,c,"limit");}
    let actor=g.agents.at_or(c.agents,cross.agent(0,0f64,0));
    let point=g.nodes.at_or(actor.node,v.zero());
    return state(g,Control{..c,phase:"actor",actor:actor,origin:point,at:plan.vec(point),agents:c.agents+1,
        best:None,score:js.infinity(),slot:0});
}
fn addRoot(program:Program,at:Surface,g:cross.Graph,c:Control)->Run {
    let seed=root(program,c.index);
    if !hull.valid(seed.point) || !is_finite(seed.angle) || !at.mask || !tensor.inside(program.o.bounds,seed.point) {
        return fail(g,c,"Road agent seeds need a passable point and heading");
    }
    if !is_finite(at.height) {return fail(g,c,"Street height must be finite");}
    let graph=cross.seed(g,seed.point,seed.angle,at.height);
    if c.index+1==length(program.roots) {return next(graph,c,program.o);}
    return state(graph,Control{..c,index:c.index+1,at:root(program,c.index+1).point});
}
fn propose(g:cross.Graph,c:Control,o:Options)->Run {
    let angle=c.actor.angle+turn(c.slot);
    let target=tensor.move(plan.vec(c.origin),heading(angle),o.step);
    let checked=cross.crossing(cross.Graph{..g,checks:g.checks+1},c.actor.node,target,o.maxChecks);
    if checked.graph.checks>o.maxChecks {return stop(checked.graph,c,"budget");}
    let pt=checked.hit.fold(fn(hit)=>hit.point,fn(u)=>target);
    let trial=Proposal{angle:angle,target:pt,hit:checked.hit,height:0f64,cost:0f64};
    return state(checked.graph,Control{..c,phase:"test",probe:0,at:pt,trial:trial});
}
fn score(program:Program,c:Control)->Control {
    let trial=c.trial;
    if trial.cost==js.infinity() {return c;}
    if !is_finite(trial.cost) || trial.cost<0f64 {return Control{..c,issue:"Road growth cost must be nonnegative or infinity"};}
    let dir=heading(trial.angle);
    let turnCost=(1f64-plan.dot(dir,heading(c.actor.angle)))*0.35f64;
    let fieldCost=c.bias.fold(fn(q)=>(1f64-m.abs(plan.dot(dir,q)))*0.24f64,fn(u)=>0f64);
    let value=trial.cost+turnCost+fieldCost+dice(program,c.draw)*0.04f64;
    if value>=c.score {return Control{..c,draw:c.draw+1};}
    return Control{..c,score:value,best:Some(trial),draw:c.draw+1};
}
fn extend(program:Program,g:cross.Graph,c:Control,proposal:Proposal)->Run {
    let id=g.nodes.len();
    let nodes=g.nodes.push(tensor.world(proposal.target,proposal.height));
    let edges=g.edges.push(cross.edge(c.actor.node,id));
    var agents:Buffer<cross.Agent>=g.agents.push(cross.agent(id,proposal.angle,c.actor.age+1));
    var draw:u32=c.draw+1;
    if dice(program,c.draw)<program.o.branchChance && c.actor.age>0 {
        let side=if dice(program,draw)<0.5f64 {-program.o.branchAngle} else {program.o.branchAngle};
        agents=agents.push(cross.agent(id,proposal.angle+side,quot_or(c.actor.age,2,0)));
        draw=draw+1;
    }
    let graph=cross.Graph{nodes:nodes,edges:edges,agents:agents,checks:g.checks};
    return next(graph,Control{..c,draw:draw},program.o);
}
fn join(g:cross.Graph,c:Control,o:Options,hit:cross.Hit,proposal:Proposal)->Run {
    let e=g.edges.at_or(hit.index,cross.edge(0,0));
    let a=plan.vec(g.nodes.at_or(e.a,v.zero()));
    let b=plan.vec(g.nodes.at_or(e.b,v.zero()));
    if strip.distance(hit.point,a)<=1.6e-7f64 {return next(cross.connect(g,c.actor.node,e.a),c,o);}
    if strip.distance(hit.point,b)<=1.6e-7f64 {return next(cross.connect(g,c.actor.node,e.b),c,o);}
    if g.edges.len()+2>o.maxSegments {return stop(g,c,"limit");}
    let id=g.nodes.len();
    let split=cross.split(g,hit.index,tensor.world(hit.point,proposal.height));
    return next(cross.connect(split,c.actor.node,id),c,o);
}
fn commit(program:Program,g:cross.Graph,c:Control)->Run {
    if c.best==None {return next(g,c,program.o);}
    let proposal=c.best.fold(fn(q)=>q,fn(u)=>c.trial);
    let hit=proposal.hit.fold(fn(h)=>h,fn(u)=>cross.Hit{index:0,point:c.at,t:0f64});
    if proposal.hit!=None {return join(g,c,program.o,hit,proposal);}
    let nearby=cross.closest(g,proposal.target,c.actor.node,program.o.snap,program.o.maxChecks);
    if nearby.graph.checks>program.o.maxChecks {return stop(nearby.graph,c,"budget");}
    if nearby.index==None {return extend(program,nearby.graph,c,proposal);}
    let id=nearby.index.fold(fn(i)=>i,fn(u)=>0);
    return state(nearby.graph,Control{..c,phase:"snap",probe:0,at:nearby.point,snap:id,trial:Proposal{..proposal,target:nearby.point}});
}
fn snapped(program:Program,g:cross.Graph,c:Control,accepted:Bool)->Run {
    let best=c.best.fold(fn(x)=>x,fn(u)=>c.trial);
    if !accepted {return extend(program,g,c,best);}
    let checked=cross.crossing(g,c.actor.node,c.trial.target,program.o.maxChecks);
    if checked.graph.checks>program.o.maxChecks {return stop(checked.graph,c,"budget");}
    if checked.hit!=None {return extend(program,checked.graph,c,best);}
    return next(cross.connect(checked.graph,c.actor.node,c.snap),c,program.o);
}
fn settle(program:Program,g:cross.Graph,c:Control,accepted:Bool)->Run {
    if c.phase=="snap" {return snapped(program,g,c,accepted);}
    let row=if accepted {score(program,c)} else {c};
    if row.issue!="" {return state(g,row);}
    if c.slot==6 {return commit(program,g,row);}
    return propose(g,Control{..row,slot:row.slot+1},program.o);
}
fn probe(program:Program,at:Surface,g:cross.Graph,c:Control)->Run {
    let origin=plan.vec(c.origin);
    if c.probe==0 {
        if !is_finite(at.height) {return fail(g,c,"Street height must be finite");}
        let d=strip.distance(origin,c.trial.target);
        if d<js.max(1.6e-7f64,program.o.step*0.04f64) || m.abs(at.height-c.origin.y)>d*program.o.maxSlope {
            return settle(program,g,c,false);
        }
    } else {
        if !at.mask || !tensor.inside(program.o.bounds,c.at) {return settle(program,g,c,false);}
        if c.probe==4 {return settle(program,g,c,true);}
    }
    let trial=if c.probe==0 {Proposal{..c.trial,height:at.height,cost:at.cost}} else {c.trial};
    let pt=tensor.move(origin,plan.sub(trial.target,origin),f64_from_u32(c.probe+1)/4f64);
    return state(g,Control{..c,trial:trial,probe:c.probe+1,at:pt});
}
fn step(program:Program,sample:Surface,s:Run)->Run {
    let c=s.c;
    if c.phase=="root" {return addRoot(program,sample,s.graph,c);}
    if c.phase=="actor" {
        if c.actor.age>=program.o.maxAge {return next(s.graph,c,program.o);}
        return propose(s.graph,Control{..c,bias:sample.major},program.o);
    }
    return probe(program,sample,s.graph,c);
}
fn road(points:List<v.Point>,i:u32,e:cross.Edge)->Road {
    let id=string_concat("road-",digits.finite(f64_from_u32(i)).fold(fn(x)=>x,fn(err)=>""));
    let path=route.polyline([points.at_or(e.a,v.zero()),points.at_or(e.b,v.zero())],route.upward());
    return Road{id:id,a:e.a,b:e.b,route:path};
}
fn result(s:Run)->Result<Outcome,String> {
    if s.c.issue!="" {return Err(s.c.issue);}
    let points=s.graph.nodes.freeze();
    let roads=s.graph.edges.freeze().map_indexed(fn(i)=>fn(e)=>road(points,i,e));
    return Ok(Outcome{status:s.c.status,points:points,edges:roads,work:Work{checks:s.graph.checks,agents:s.c.agents}});
}
pub fn growStreets(roots:List<Seed>,o:Options,surface:fn(p.UV)->Surface)->Result<Outcome,String> {
    let program=prepare(roots,o);
    let run=repeat_until(program.limit0,start(program),fn(s)=>s.c.status!="" || s.c.issue!="",
        fn(i)=>fn(s)=>step(program,surface(s.c.at),s));
    return result(run);
}
