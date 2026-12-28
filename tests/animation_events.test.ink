module StudioAnimationEventsTests;
import "../src/animation_events.ink" as e;
fn rows()->List<e.Named> {
    return [e.Named{..e.named("lift",2f64),payload:Some(23)},e.named("plant",0f64),e.named("step",0f64)];
}
fn reverse()->Result<Bool,String> {
    let shoe=e.Legacy{time:0f64,name:"shoe",enabled:true,typed:false};
    let p=e.playback(rows(),[shoe,e.Legacy{..shoe,typed:true},e.Legacy{..shoe,enabled:false}],2f64,true,"clip",-2f64)?;
    let hit=e.triggers(p,-1f64,1f64)?;
    let after=e.triggers(p,1f64,1.1f64)?;
    let valid=e.timeAt(p,1,1f64)==Ok(2f64)&&e.timeAt(p,1,0.5f64)==Err("Invalid event cycle");
    return Ok(valid&&hit.map(fn(v)=>v.id)==["event:0","cue:0","event:1","event:2","event:0"]&&
        hit.map(fn(v)=>v.cycle)==[0f64,0f64,0f64,0f64,1f64]&&hit.map(fn(v)=>v.sourceTime)==[2f64,0f64,0f64,0f64,2f64]&&
        hit.map(fn(v)=>v.time)==[0f64,1f64,1f64,1f64,1f64]&&hit.map(fn(v)=>v.payload)==[Some(23),None,None,None,Some(23)]&&length(after)==0);
}
fn test_reverse_seam()->Bool {return reverse()==Ok(true);}
fn test_names()->Bool {
    let s="012345678901234567890123456789012345678901234567890123456789012";
    let prefix=string_concat(s,s);
    let name=string_concat(prefix,"🦶");
    return e.nameOK(name)&&!e.nameOK(string_concat(name,"a"))&&!e.nameOK("　 ")&&!e.nameOK("toString")&&
        e.prepare([e.named("a",0f64),e.Named{..e.named("b",1f64),id:Some("event:0")}],1f64)==Err("Invalid or duplicate named animation event");
}
fn paused()->Result<Bool,String> {
    let p=e.playback(rows(),[],2f64,true,"loop",0f64)?;
    let first=e.triggers(p,-1f64,9f64)?;
    let q=e.playback(rows(),[],2f64,true,"loop",2f64)?;
    return Ok(first.map(fn(v)=>v.name)==["plant","step"]&&!p.lane.repeat&&e.triggers(q,1f64,0f64)==Err("Invalid event range")&&
        e.triggers(q,0f64,20000f64)==Err("Event range exceeds budget")&&e.due(0.30000000000000004f64,0.3f64));
}
fn test_pause_budget()->Bool {return paused()==Ok(true);}
fn test_contact_responses()->Bool {
    let plant=e.Response.Hold(e.Contact{contact:"sole",action:"plant"});
    let lift=e.Response.Hold(e.Contact{contact:"sole",action:"release"});
    let shoe=e.Response.Audio(e.Sound{..e.sound("shoe"),contact:Some("sole")});
    let items=[plant,shoe,e.Response.Visual(e.effect("impact"))];
    let routes=[e.Route{name:"plant",items:items},e.Route{name:"lift",items:[lift]}];
    return e.responses(routes).fold(fn(b)=>b.contacts==["sole"]&&e.lookup(b,"plant")==items&&e.lookup(b,"lift")==[lift],fn(err)=>false)&&
        e.responses([e.Route{name:"hit",items:[e.Response.Visual(e.effect("freeze"))]}])==Err("Invalid animation event response");
}

fn walk()->Result<Bool,String> {
    let p=e.playback([e.named("plant",0f64),e.named("lift",1f64)],[],2f64,true,"clip",1f64)?;
    let plant=e.Response.Hold(e.Contact{contact:"sole",action:"plant"});
    let lift=e.Response.Hold(e.Contact{contact:"sole",action:"release"});
    let shoe=e.Response.Audio(e.Sound{..e.sound("shoe"),contact:Some("sole")});
    let hit=e.Response.Visual(e.effect("impact"));
    let b=e.responses([e.Route{name:"plant",items:[plant,shoe,hit]},e.Route{name:"lift",items:[lift]}])?;
    if e.bind(p,b,[])!=Err("Missing animation event contact") {return Ok(false);}
    let start=e.bind(p,b,["sole"])?;
    return verifyWalk(start,[None,Some(plant),Some(shoe),Some(hit)]);
}
fn verifyWalk(start:e.Player,expected:List<Option<e.Response>>)->Result<Bool,String> {
    let planted=e.advance(start,0f64)?;
    let quiet=e.advance(planted,0.04f64)?;
    let raised=e.advance(quiet,1f64)?;
    let repeat=e.advance(raised,2f64)?;
    return Ok(planted.contacts==["sole"]&&
        planted.notices.map(fn(n)=>n.response)==expected&&
        planted.view.overlays.map(fn(o)=>o.blend)==["difference"]&&quiet.contacts==["sole"]&&quiet.notices==[]&&quiet.view.overlays==[]&&
        raised.contacts==[]&&raised.sourceTime==1f64&&repeat.sourceTime==0f64&&repeat.contacts==["sole"]&&repeat.view==planted.view&&
        e.advance(repeat,1f64)==Err("Reset before playing backward"));
}
fn test_walk_cycle()->Bool {return walk()==Ok(true);}
