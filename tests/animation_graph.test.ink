module StudioAnimationGraphTests;
import "../src/animation_graph.ink" as g;
import "../src/animation_events.ink" as e;
import "../src/animation_clip.ink" as c;
import "../src/animation_motion_layers.ink" as motion;
import "../src/animation_timing.ink" as t;
fn track(name:String,values:List<f64>)->c.Track {return c.Track{part:0,channel:name,keys:[t.key(0f64,values)]};}
fn asset(id:String,tracks:List<c.Track>,events:List<e.Named>)->g.Asset {
    return g.Asset{source:motion.source(c.clip(id,1f64,false,tracks)),events:events,cues:[]};
}
fn library()->List<g.Asset> {
    let base=asset("base",[track("pos",[8f64,0f64,0f64])],[]);
    let wind=asset("wind",[track("rot",[0f64,170f64,0f64]),track("pos",[2f64,0f64,0f64])],[e.named("strike",0.3f64)]);
    let recover=asset("recover",[track("rot",[0f64,-170f64,0f64])],[e.named("plant",0f64),e.named("rest",0.2f64)]);
    return [base,wind,recover];
}
fn layer()->g.Layer {
    let strike=g.Transition{..g.transition("strike","wind","recover"),on:Some("strike"),duration:0.4f64};
    let exit=g.Transition{..g.transition("done","recover","exit"),on:Some("rest"),duration:0f64};
    return g.Layer{id:"action",entry:"wind",enabled:true,states:[g.state("wind","wind"),g.state("recover","recover")],transitions:[strike,exit]};
}
fn machine()->Result<g.Graph,String> {
    let base=g.Layer{id:"base",entry:"idle",enabled:true,states:[g.state("idle","base")],transitions:[]};
    let route=e.Route{name:"plant",items:[e.Response.Hold(e.Contact{contact:"sole",action:"plant"})]};
    return g.create(library(),[base,layer()],[],[route]);
}
fn check(a:g.Graph,b:g.Graph,d:g.Graph)->Result<Bool,String> {
    let first=g.pose(a)?;
    let mid=g.pose(b)?;
    let last=g.pose(d)?;
    return Ok(a.events.map(fn(v)=>v.kind)==[0,1,2,0]&&a.output.contacts==["sole"]&&c.get(first,0,"pos",[])==[2f64,0f64,0f64]&&
        c.get(mid,0,"rot",[])==[0f64,180f64,0f64]&&c.get(mid,0,"pos",[])==[5f64,0f64,0f64]&&b.events.map(fn(v)=>v.kind)==[0]&&
        d.events.map(fn(v)=>v.kind)==[1,3]&&d.output.contacts==["sole"]&&c.get(last,0,"pos",[])==[8f64,0f64,0f64]&&length(last)==1);
}
fn walk()->Result<Bool,String> {
    let s=machine()?;
    let a=g.advance(s,0.3f64)?;
    let b=g.advance(a,0.2f64)?;
    let d=g.advance(b,0.2f64)?;
    return check(a,b,d);
}
fn test_layered_attack()->Bool {return walk()==Ok(true);}
fn triggerGraph()->Result<g.Graph,String> {
    let inputs=[g.Input{id:"go",kind:"trigger",value:0f64},g.Input{id:"speed",kind:"number",value:0f64}];
    let tests=[g.Test{input:"go",op:"fired",value:0f64},g.Test{input:"speed",op:"gt",value:0.5f64}];
    let start=g.Transition{..g.transition("start","idle","run"),duration:0f64,conditions:tests};
    let states=[g.state("idle","base"),g.State{..g.state("run","wind"),speed:-2f64}];
    let body=g.Layer{id:"body",entry:"idle",states:states,transitions:[start],enabled:true};
    return g.create(library(),[body],inputs,[]);
}
fn start(s:g.Graph)->Result<g.Graph,String> {
    let fired=g.fire(s,"go")?;
    let a=g.advance(fired,0.1f64)?;
    let enabled=g.set(a,"speed",1f64)?;
    return g.advance(enabled,0.1f64);
}
fn triggers()->Result<Bool,String> {
    let s=triggerGraph()?;
    let idle=start(s)?;
    let fire=g.fire(idle,"go")?;
    let run=g.advance(fire,0.35f64)?;
    return Ok(idle.layers.map(fn(p)=>g.current(p))==["idle"]&&run.layers.map(fn(p)=>g.current(p))==["run"]&&
        run.events.map(fn(v)=>v.kind)==[1,2,0]&&run.events.map(fn(v)=>v.time)==[0.2f64,0.2f64,0.55f64]&&
        g.reset(run)==s&&g.advance(run,-1f64)==Err("Invalid animation graph step"));
}
fn test_trigger_reverse()->Bool {return triggers()==Ok(true);}
fn test_unknown_clip()->Bool {return g.create([],[layer()],[],[])==Err("Unknown animation clip");}
fn report()->Result<Bool,String> {
    let s=machine()?;
    let mid=g.advance(s,0.5f64)?;
    let end=g.advance(s,0.7f64)?;
    let action=g.frame(mid).filter(fn(row)=>row.id=="action");
    return Ok(action.map(fn(v)=>v.transition)==[Some("strike")]&&action.map(fn(v)=>v.samples.map(fn(q)=>q.weight))==[[0.5f64,0.5f64]]&&
        action.map(fn(v)=>v.samples.map(fn(q)=>q.time))==[[0.5f64,0.2f64]]&&g.frame(end).map(fn(v)=>v.state)==["idle","exit"]);
}
fn test_seek_across_fade()->Bool {return report()==Ok(true);}
fn turn(bindings:Option<List<e.Route>>)->Result<List<f64>,String> {
    let a=asset("a",[track("rot",[0f64,170f64,0f64])],[]);
    let b=asset("b",[track("rot",[0f64,-170f64,0f64])],[]);
    let rule=g.Transition{..g.transition("turn","a","b"),gate:Some(0.25f64),duration:0.5f64};
    let body=g.Layer{id:"body",enabled:true,entry:"a",states:[g.state("a","a"),g.state("b","b")],transitions:[rule]};
    let cue=e.Legacy{time:0.1f64,name:"foot",enabled:true,typed:false};
    let unused=asset("idle",[],[e.named("rest",0f64)]);
    let start=g.machine([g.Asset{..a,cues:[cue]},b,unused],[body],[],bindings)?;
    let mid=g.advance(start,0.5f64)?;
    let values=g.pose(mid)?;
    let frame=g.frame(mid);
    if frame.map(fn(q)=>q.elapsed)!=[0.25f64]||frame.map(fn(q)=>q.state)!=["b"] {return Err("Exit time overshoot lost");}
    return Ok(c.get(values,0,"rot",[]));
}
fn test_machine_clock()->Bool {
    return turn(None)==Ok([0f64,0f64,0f64])&&turn(Some([]))==Ok([0f64,180f64,0f64]);
}
