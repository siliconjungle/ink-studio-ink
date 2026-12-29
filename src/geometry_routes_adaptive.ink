module Studio.GeometryRoutesAdaptive;
import "geometry_routes_transport.ink" as model;
import "geometry_routes_pressure.ink" as solver;
import "geometry_routes_conductance.ink" as c;
import "geometry_routes.ink" as route;
import "geometry_math.ink" as m;
import "portcurve_transport.ink" as kernel;
import "rig.ink" as v;

record State {tick:u32,controls:c.Controls,solution:solver.Solution,}
record Simulation {instance:u64,network:model.Network,initial:State,current:State,}
record Checkpoint {instance:u64,network:model.Network,seed:c.Controls,state:State,}
record Node {id:String,at:Option<v.Point>,pressure:Option<f64>,pinned:Bool,net:f64,}
record Edge {id:String,from:String,to:String,route:Option<route.Route>,resistance:f64,minCapacity:f64,maxCapacity:f64,
    capacity:f64,integrity:f64,conductance:f64,flow:f64,utilization:f64,}
record Frame {tick:u32,time:f64,nodes:List<Node>,edges:List<Edge>,stats:solver.Stats,}
record Pressure {id:String,value:Option<f64>,}
record Health {id:String,value:f64,}

// The caller assigns an instance ID per network. Copies and branches of
// the same immutable simulation retain it, including after edits and reset.
pub fn adaptiveTransport(instance:u64,nodes:List<model.Node>,edges:List<model.Edge>,options:model.Options)->Result<Simulation,String> {
    let data=model.prepare(nodes,edges,options)?;
    let initial=solver.solve(data.network.solver,data.controls,c.empty(),0)?;
    let state=State{tick:0,controls:data.controls,solution:initial};
    return Ok(Simulation{instance:instance,network:data.network,initial:state,current:state});
}
fn nodeFrame(nodes:List<model.Node>,s:State)->List<Node> {
    let net=c.vector(s.solution.net);
    let pressure=c.vector(s.solution.pressure);
    var rows:Buffer<Node>=Buffer.empty();
    var i:u32=0;
    for n in nodes {
        let pin=s.controls.boundary.at_or(i,None);
        let live=s.solution.driven.at_or(i,false);
        let value:Option<f64>=if live {Some(pressure.at_or(i,0f64))} else {None};
        rows=rows.push(Node{id:n.id,at:n.at,pressure:value,pinned:pin!=None,net:net.at_or(i,0f64)});
        i=i+1;
    }
    return rows.freeze();
}
fn edgeFrame(lines:List<model.Line>,s:State)->List<Edge> {
    let currents=c.vector(s.solution.flow);
    let conductance=c.vector(s.solution.conductance);
    let capacities=c.vector(s.controls.capacity);
    let health=c.vector(s.controls.integrity);
    var rows:Buffer<Edge>=Buffer.empty();
    var i:u32=0;
    for line in lines {
        let amount=capacities.at_or(i,0f64);
        let integrity=health.at_or(i,0f64);
        let limit0=amount*integrity;
        let flow=currents.at_or(i,0f64);
        let use=if limit0==0f64 {0f64} else {m.abs(flow)/limit0};
        rows=rows.push(Edge{id:line.id,from:line.from,to:line.to,route:line.route,resistance:line.resistance,minCapacity:line.minCapacity,
            maxCapacity:line.maxCapacity,capacity:amount,integrity:integrity,conductance:conductance.at_or(i,0f64),flow:flow,utilization:use});
        i=i+1;
    }
    return rows.freeze();
}
pub fn frame(sim:Simulation)->Frame {
    let now=sim.current;
    return Frame{tick:now.tick,time:f64_from_u32(now.tick)*sim.network.options.dt,nodes:nodeFrame(sim.network.nodes,now),
        edges:edgeFrame(sim.network.lines,now),stats:now.solution.stats};
}
pub fn node(data:Frame,id:String)->Option<Node> {
    let empty:Option<Node>=None;
    return foldl(data.nodes,empty,fn(n)=>fn(found)=>if n.id==id {Some(n)} else {found});
}
pub fn edge(data:Frame,id:String)->Option<Edge> {
    let empty:Option<Edge>=None;
    return foldl(data.edges,empty,fn(e)=>fn(found)=>if e.id==id {Some(e)} else {found});
}

record Slot {id:String,index:u32,}
fn names(ids:List<String>)->Map<u32,List<Slot>> {
    var map:Map<u32,List<Slot>>=Map.empty();
    var i:u32=0;
    for id in ids {
        let key=model.hash(id);
        let entries=map.get_or(key,[]);
        map=map.set(key,entries.concat([Slot{id:id,index:i}]));
        i=i+1;
    }
    return map;
}
fn slot(entries:List<Slot>,id:String,absent:u32)->u32 {
    return foldl(entries,absent,fn(row)=>fn(found)=>if row.id==id {row.index} else {found});
}
fn pressures(nodes:List<model.Node>,old:List<Option<f64>>,edits:List<Pressure>)->Result<List<Option<f64>>,String> {
    if length(edits)==0 {return Ok(old);}
    let ids=names(nodes.map(fn(item)=>item.id));
    var values:Buffer<Option<f64>>=Buffer.empty();
    for value in old {values=values.push(value);}
    var issue:String="";
    for change0 in edits {
        if issue=="" {
            let i=slot(ids.get_or(model.hash(change0.id),[]),change0.id,length(old));
            if i==length(old) || !model.pin(change0.value) {issue=c.issue(string_concat("invalid pressure edit for ",change0.id));}
            else {values=values.set(i,change0.value);}
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(values.freeze());
}
fn integrity(lines:List<model.Line>,old:List<f64>,edits:List<Health>)->Result<List<f64>,String> {
    if length(edits)==0 {return Ok(old);}
    let ids=names(lines.map(fn(item)=>item.id));
    var values:Buffer<f64>=c.vector(old);
    var issue:String="";
    for change0 in edits {
        if issue=="" {
            let i=slot(ids.get_or(model.hash(change0.id),[]),change0.id,length(old));
            if i==length(old) || !model.range(change0.value,0f64,1f64) {issue=c.issue(string_concat("invalid integrity edit for ",change0.id));}
            else {values=values.set(i,change0.value);}
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(values.freeze());
}
pub fn edit(sim:Simulation,pins:List<Pressure>,health:List<Health>)->Result<Simulation,String> {
    let old=sim.current.controls;
    let boundary=pressures(sim.network.nodes,old.boundary,pins)?;
    let values=integrity(sim.network.lines,old.integrity,health)?;
    let controls=c.Controls{..old,boundary:boundary,integrity:values};
    let solution=solver.solve(sim.network.solver,controls,solver.prior(sim.current.solution),0)?;
    let now=State{..sim.current,controls:controls,solution:solution};
    return Ok(Simulation{..sim,current:now});
}
record Draft {current:State,issue:String,spent:u32,}
fn advance(net:model.Network,draft:Draft)->Draft {
    let work=draft.spent+length(net.rates);
    if work>net.solver.maxWork {return Draft{..draft,issue:c.budget()};}
    let old=draft.current;
    let capacity=kernel.capacities(net.rates,old.controls.capacity,old.solution.flow,net.options.exponent,net.options.dt);
    let controls=c.Controls{..old.controls,capacity:capacity};
    let result=solver.solve(net.solver,controls,solver.prior(old.solution),work);
    let issue=result.fold(fn(x)=>"",fn(err)=>err);
    let solution=result.fold(fn(x)=>x,fn(err)=>old.solution);
    let current=State{tick:old.tick+1,controls:controls,solution:solution};
    return Draft{current:current,issue:issue,spent:solution.spent};
}
// Each call shares one work allowance. A failed batch yields no new state.
pub fn step(sim:Simulation,amount:u32)->Result<Simulation,String> {
    if amount>300 || sim.current.tick+amount>100000000 {return Err(c.issue("invalid timestep count"));}
    let start=Draft{current:sim.current,issue:"",spent:0};
    let result=repeat_until(amount,start,fn(d)=>d.issue!="",fn(i)=>fn(d)=>advance(sim.network,d));
    if result.issue!="" {return Err(result.issue);}
    return Ok(Simulation{..sim,current:result.current});
}
pub fn checkpoint(sim:Simulation)->Checkpoint {
    return Checkpoint{instance:sim.instance,network:sim.network,seed:sim.initial.controls,state:sim.current};
}
pub fn restore(sim:Simulation,saved:Checkpoint)->Result<Simulation,String> {
    if sim.instance!=saved.instance || sim.network!=saved.network || sim.initial.controls!=saved.seed {
        return Err(c.issue("checkpoint belongs to a different network"));
    }
    return Ok(Simulation{..sim,current:saved.state});
}
pub fn reset(sim:Simulation)->Simulation {return Simulation{..sim,current:sim.initial};}
