module Studio.GeometryRoutesAdaptiveTests;
import "../src/geometry_routes_adaptive.ink" as t;
import "../src/geometry_routes_transport.ink" as spec;
import "../src/geometry_routes_pressure.ink" as solver;
import "../src/geometry_routes.ink" as route;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as v;
import "../src/js_math.ink" as js;
import "std:binary64_decimal" as digits;

fn empty()->t.Frame {
    let stats=solver.Stats{iterations:0,residualHead:1f64,imbalance:1f64,supplied:0f64,delivered:0f64};
    return t.Frame{tick:0,time:0f64,nodes:[],edges:[],stats:stats};
}
fn frame(sim:Result<t.Simulation,String>)->t.Frame {return sim.fold(fn(x)=>t.frame(x),fn(err)=>empty());}
fn node(data:t.Frame,id:String)->t.Node {
    let default0=t.Node{id:"",at:None,pressure:None,pinned:false,net:js.nan()};
    return t.node(data,id).fold(fn(x)=>x,fn(u)=>default0);
}
fn edge(data:t.Frame,id:String)->t.Edge {
    let default0=t.Edge{id:"",from:"",to:"",route:None,resistance:0f64,minCapacity:0f64,maxCapacity:0f64,
        capacity:0f64,integrity:0f64,conductance:0f64,flow:js.nan(),utilization:0f64};
    return t.edge(data,id).fold(fn(x)=>x,fn(u)=>default0);
}
fn pipe(id:String,a:String,b:String,capacity:f64,resistance:f64)->spec.Edge {
    return spec.Edge{..spec.edge(id,a,b),capacity:Some(capacity),resistance:Some(resistance)};
}
fn edit(id:String,value:Option<f64>)->t.Pressure {return t.Pressure{id:id,value:value};}
fn health(id:String,value:f64)->t.Health {return t.Health{id:id,value:value};}
fn error(value:Result<t.Simulation,String>)->String {return value.fold(fn(x)=>"",fn(e)=>e);}

fn located(id:String,x:f64,pressure:Option<f64>)->spec.Node {
    return spec.Node{..spec.node(id,pressure),at:Some(v.point(x,0f64,0f64))};
}
fn test_conserved_path()->Bool {
    let nodes=[located("source",0f64,Some(1f64)),located("middle",1f64,None),located("sink",2f64,Some(0f64))];
    let points=[v.zero(),v.point(0.4f64,0.35f64,0f64),v.point(1f64,0f64,0f64)];
    let input=spec.Edge{..pipe("supply","source","middle",0.2f64,0f64),points:Some(points)};
    let output=pipe("return","sink","middle",0.2f64,1f64);
    let data=frame(t.adaptiveTransport(1,nodes,[input,output],spec.defaults()));
    let middle=node(data,"middle");
    let pressure=middle.pressure.fold(fn(x)=>x,fn(u)=>0f64);
    let supply=edge(data,"supply");
    let path=supply.route.fold(fn(x)=>x,fn(u)=>route.invalid(1));
    return m.abs(pressure-2f64/3f64)<1e-8f64 && m.abs(supply.flow-1f64/15f64)<1e-8f64 &&
        m.abs(edge(data,"return").flow+1f64/15f64)<1e-8f64 && m.abs(middle.net)<1e-8f64 && !middle.pinned &&
        m.abs(data.stats.supplied-data.stats.delivered)<1e-8f64 && supply.utilization<=1f64 &&
        m.abs(path.length-1.2261294901092228f64)<1e-12f64 && route.sample(path,1f64).point==v.point(1f64,0f64,0f64);
}
record Bypass {before:t.Frame,cut:t.Frame,after:t.Frame,repaired:t.Frame,}
fn bypass()->Result<Bypass,String> {
    let nodes=[spec.node("in",Some(1f64)),spec.node("out",Some(0f64)),spec.node("bypass",None),spec.node("spur",None)];
    let edges=[pipe("main","in","out",0.39f64,0f64),pipe("b1","in","bypass",0.11f64,2f64),
        pipe("b2","bypass","out",0.11f64,2f64),pipe("idle","out","spur",0.43f64,0f64)];
    let start=t.adaptiveTransport(2,nodes,edges,spec.defaults())?;
    let before=t.step(start,8)?;
    let cut=t.edit(before,[],[health("main",0f64)])?;
    let after=t.step(cut,18)?;
    let fixed=t.edit(after,[],[health("main",0.3f64)])?;
    return Ok(Bypass{before:t.frame(before),cut:t.frame(cut),after:t.frame(after),repaired:t.frame(fixed)});
}
fn test_damaged_bypass()->Bool {
    let data=bypass().fold(fn(x)=>x,fn(err)=>Bypass{before:empty(),cut:empty(),after:empty(),repaired:empty()});
    let before=data.before;
    let cut=data.cut;
    let after=data.after;
    let line=t.edge(cut,"main").fold(fn(x)=>x,fn(u)=>edge(empty(),""));
    return cut.tick==before.tick && cut.tick==8 && line.flow==0f64 && line.utilization==0f64 && edge(before,"idle").flow==0f64 &&
        edge(before,"main").capacity>0.39f64 && edge(before,"idle").capacity<0.43f64 &&
        edge(after,"b1").capacity>edge(cut,"b1").capacity && after.stats.delivered>cut.stats.delivered &&
        edge(after,"main").capacity<line.capacity && m.abs(edge(after,"main").capacity-0.20270261247311622f64)<1e-10f64 &&
        m.abs(after.stats.delivered-0.1310687558987931f64)<1e-10f64 && edge(data.repaired,"main").flow>0f64;
}
record Flip {before:t.Frame,after:t.Frame,single:t.Frame,issue:String,}
fn reversal()->Result<Flip,String> {
    let nodes=[spec.node("a",Some(1f64)),spec.node("b",Some(0f64)),spec.node("c",None),spec.node("d",None)];
    let edges=[pipe("x","a","b",0.4f64,0f64),pipe("y","c","d",0.3f64,0f64)];
    let start=t.adaptiveTransport(3,nodes,edges,spec.defaults())?;
    let flip=t.edit(start,[edit("a",Some(0f64)),edit("b",Some(1f64))],[])?;
    let failed=t.edit(flip,[edit("a",Some(1f64))],[health("bad",0f64)]);
    let unpin=t.edit(flip,[edit("b",None)],[])?;
    return Ok(Flip{before:t.frame(start),after:t.frame(flip),single:t.frame(unpin),issue:error(failed)});
}
fn test_floating()->Bool {
    let data=reversal().fold(fn(x)=>x,fn(err)=>Flip{before:empty(),after:empty(),single:empty(),issue:err});
    let flip=data.after;
    let island=node(flip,"c");
    return island.pressure==None && edge(flip,"x").flow== -edge(data.before,"x").flow && edge(flip,"y").flow==0f64 &&
        data.issue=="Adaptive transport: invalid integrity edit for bad" && node(flip,"a").pressure==Some(0f64) &&
        edge(data.single,"x").flow==0f64 && !node(data.single,"b").pinned && t.node(flip,"missing")==None && t.edge(flip,"missing")==None;
}
fn test_growth_controls()->Bool {
    let nodes=[spec.node("A",Some(1f64)),spec.node("B",Some(0.25f64))];
    let line=spec.Edge{..spec.edge("line","A","B"),minCapacity:0.3f64,maxCapacity:0.9f64,integrity:0.6f64,
        reinforce:Some(1.7f64),decay:Some(0.37f64),flowScale:Some(0.6f64),resistance:Some(0.5f64)};
    let options=spec.Options{..spec.defaults(),dt:0.6f64,exponent:1.4f64};
    let start=t.adaptiveTransport(4,nodes,[line],options);
    let after=start.fold(fn(x)=>frame(t.step(x,12)),fn(err)=>empty());
    return edge(frame(start),"line").capacity==0.3f64 && after.tick==12 && m.abs(after.time-7.2f64)<1e-10f64 &&
        m.abs(edge(after,"line").capacity-0.5367582135807386f64)<1e-10f64 && m.abs(after.stats.delivered-0.16102746407422158f64)<1e-10f64;
}
fn junction(instance:u64)->Result<t.Simulation,String> {
    let nodes=[spec.node("a",Some(1f64)),spec.node("junction",None),spec.node("b",Some(0f64))];
    let edges=[spec.edge("x","a","junction"),spec.edge("y","junction","b")];
    return t.adaptiveTransport(instance,nodes,edges,spec.Options{..spec.defaults(),maxWork:70});
}
fn run(sim:t.Simulation)->Result<t.Simulation,String> {
    let edited=t.edit(sim,[edit("a",Some(0.75f64))],[health("y",0.5f64)])?;
    return t.step(edited,1);
}
record Replay {before:t.Frame,first:t.Frame,replay:t.Frame,reset:t.Frame,failure:String,foreign:String,}
fn compare()->Result<Replay,String> {
    let sim=junction(20)?;
    let saved=t.checkpoint(sim);
    let failure=error(t.step(sim,3));
    let first=run(sim)?;
    let restored=t.restore(first,saved)?;
    let replay=run(restored)?;
    let other=junction(21)?;
    let rejected=error(t.restore(replay,t.checkpoint(other)));
    return Ok(Replay{before:t.frame(sim),first:t.frame(first),replay:t.frame(replay),reset:t.frame(t.reset(replay)),failure:failure,foreign:rejected});
}
fn test_checkpoint_replay()->Bool {
    let failed=Replay{before:empty(),first:empty(),replay:empty(),reset:empty(),failure:"",foreign:""};
    let result=compare().fold(fn(x)=>x,fn(err)=>failed);
    let expected=result.first;
    let replay=result.replay;
    let source=t.node(result.reset,"a");
    return replay==expected && result.failure=="Adaptive transport: step exceeds its work budget" && result.before.tick==0 &&
        edge(result.before,"x").capacity==0.18f64 && replay.tick==1 && m.abs(replay.stats.delivered-0.0906265739906307f64)<1e-10f64 &&
        result.reset==result.before && source.map(fn(n)=>n.pressure)==Some(Some(1f64)) &&
        result.foreign=="Adaptive transport: checkpoint belongs to a different network";
}
fn resume(sim:t.Simulation)->Bool {
    let second=frame(t.step(sim,2));
    let unchanged=frame(t.step(sim,0));
    let exhausted=t.Simulation{..sim,current:t.State{..sim.current,tick:100000000}};
    return second.tick==2 && unchanged==t.frame(sim) &&
        error(t.step(sim,301))=="Adaptive transport: invalid timestep count" &&
        error(t.step(exhausted,1))=="Adaptive transport: invalid timestep count" &&
        error(t.edit(sim,[edit("nobody",None)],[]))=="Adaptive transport: invalid pressure edit for nobody" &&
        error(t.edit(sim,[edit("a",Some(1.01f64))],[]))=="Adaptive transport: invalid pressure edit for a" &&
        error(t.edit(sim,[],[health("x",-1f64)]))=="Adaptive transport: invalid integrity edit for x";
}
fn test_edit_limits()->Bool {
    let sim=junction(32);
    let zero=sim.fold(fn(x)=>frame(t.step(x,0)),fn(err)=>empty());
    return zero.tick==0 && sim.fold(fn(x)=>resume(x),fn(err)=>false);
}
fn test_bad_edges()->Bool {
    let nodes=[located("a",0f64,Some(1f64)),located("b",1f64,Some(0f64))];
    let x=spec.edge("line","a","b");
    let o=spec.defaults();
    let bad="Adaptive transport: invalid edge, endpoints, or capacity controls";
    let miss=spec.Edge{..x,points:Some([v.zero(),v.point(1.1f64,0f64,0f64)])};
    return error(t.adaptiveTransport(33,nodes,[x,x],o))==bad && error(t.adaptiveTransport(33,nodes,[spec.Edge{..x,to:"a"}],o))==bad &&
        error(t.adaptiveTransport(33,nodes,[spec.Edge{..x,from:"c"}],o))==bad &&
        error(t.adaptiveTransport(33,nodes,[spec.Edge{..x,integrity:js.nan()}],o))==bad &&
        error(t.adaptiveTransport(33,nodes,[miss],o))=="Adaptive transport: edge points must meet their positioned endpoints" &&
        error(t.adaptiveTransport(33,nodes,[spec.Edge{..x,resistance:Some(-1f64)}],o))=="Adaptive transport: invalid edge resistance";
}
fn test_names_and_graph()->Bool {
    let word=foldl(buffer_fill(64,"🌱").freeze(),"",fn(ch)=>fn(text)=>string_concat(text,ch));
    let a=spec.node(word,Some(1f64));
    let b=spec.node("b",Some(0f64));
    let lines=[spec.edge("line",word,"b")];
    let o=spec.defaults();
    let bad="Adaptive transport: nodes need unique IDs and valid points or pressures";
    let controls="Adaptive transport: invalid graph or solver controls";
    let valid=frame(t.adaptiveTransport(33,[a,b],lines,o));
    let tooLong=spec.node(string_concat(word,"a"),Some(1f64));
    return node(valid,word).pressure==Some(1f64) && error(t.adaptiveTransport(33,[tooLong,b],lines,o))==bad &&
        error(t.adaptiveTransport(33,[a,b,b],lines,o))==bad && error(t.adaptiveTransport(33,[a,b],[],o))==controls &&
        error(t.adaptiveTransport(33,[a,b],lines,spec.Options{..o,dt:0f64}))==controls;
}
