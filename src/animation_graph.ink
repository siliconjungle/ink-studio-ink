module StudioAnimationGraph;
import "animation_events.ink" as e;
import "animation_machine.ink" as m;
import "animation_clip.ink" as c;
import "animation_motion_layers.ink" as motion;
import "animation_timing.ink" as timing;

// Slot zero is the exit state. Resolve names once when authoring, then
// hand the native timed machine only ordinals and its sorted event lanes.
record Asset {source:motion.Source,events:List<e.Named>,cues:List<e.Legacy>,}
record State {id:String,clip:Option<String>,speed:f64,playback:String,}
record Input {id:String,kind:String,value:f64,}
record Test {input:String,op:String,value:f64,}
record Transition {id:String,from:String,to:String,on:Option<String>,gate:Option<f64>,duration:f64,smooth:Bool,enabled:Bool,conditions:List<Test>,}
record Layer {id:String,entry:String,states:List<State>,transitions:List<Transition>,enabled:Bool,}
record Slot {name:String,source:Option<motion.Source>,play:e.Playback,clock:m.Clip,}
record Program {timed:Bool,layer:Layer,exit:Slot,slots:List<Slot>,rules:List<m.Rule>,entry:u32,run:m.Run,}
record Event {layer:String,state:String,prior:String,transition:String,kind:u32,time:f64,hit:Option<e.Trigger>,}
record Graph {layers:List<Program>,defaults:List<Input>,inputs:List<Input>,events:List<Event>,output:e.Player,}
pub fn asset(s:motion.Source)->Asset {
    let named=c.named(s.clip);
    let cues=c.legacy(s.clip);
    return Asset{source:s,events:named,cues:cues};
}
pub fn state(id:String,clip:String)->State {return State{id:id,clip:Some(clip),speed:1f64,playback:"clip"};}
pub fn transition(id:String,from:String,to:String)->Transition {
    return Transition{id:id,from:from,to:to,on:None,gate:None,duration:0.15f64,smooth:true,enabled:true,conditions:[]};
}
fn find(ids:List<String>,name:String)->u32 {
    var i:u32=0;
    var found:u32=0;
    for id in ids {i=i+1;if id==name {found=i;}}
    return found;
}
fn identifiers(ids:List<String>)->Bool {
    var ok:Bool=true;
    var seen:List<String>=[];
    for id in ids {ok=ok&&e.nameOK(id)&&find(seen,id)==0;seen=seen.concat([id]);}
    return ok;
}
fn validInput(a:Input)->Bool {
    if a.kind=="number" {return is_finite(a.value);}
    return a.kind=="trigger"||(a.kind=="boolean"&&(a.value==0f64||a.value==1f64));
}
fn input(inputs:List<Input>,id:String)->Input {
    return inputs.filter(fn(v)=>v.id==id).at_or(0,Input{id:"",kind:"",value:0f64});
}
fn validTest(inputs:List<Input>,test:Test)->Bool {
    let a=input(inputs,test.input);
    if a.kind=="trigger" {return test.op=="fired";}
    if !validInput(Input{..a,value:test.value}) {return false;}
    if test.op=="eq"||test.op=="ne" {return true;}
    return a.kind=="number"&&(test.op=="lt"||test.op=="le"||test.op=="gt"||test.op=="ge");
}
fn condition(inputs:List<Input>,test:Test)->m.Condition {
    let a=input(inputs,test.input);
    let same=if test.op=="fired" {a.value==1f64} else {a.value==test.value};
    return m.Condition{op:test.op,actual:if same {1} else {0},expected:1,value:a.value,threshold:test.value};
}
fn cue(p:e.Playback,names:List<String>,row:e.Entry)->m.Cue {
    return m.Cue{name:find(names,p.rows.at_or(row.index,e.named("",0f64)).name),at:row.at};
}
fn slot(s:State,assets:List<Asset>,names:List<String>)->Result<Slot,String> {
    let found=assets.filter(fn(v)=>s.clip==Some(v.source.clip.id));
    if s.clip!=None&&length(found)!=1 {return Err("Unknown animation clip");}
    let a=found.at_or(0,asset(motion.source(c.clip("",1f64,false,[]))));
    let clip=a.source.clip;
    let p=e.playback(a.events,a.cues,clip.duration,clip.loop,s.playback,s.speed)?;
    let cues=p.lane.rows.map(fn(v)=>cue(p,names,v));
    let clock=m.Clip{duration:clip.duration,speed:s.speed,span:p.lane.span,loop:p.lane.repeat,cues:cues};
    return Ok(Slot{name:s.id,source:if s.clip==None {None} else {Some(a.source)},play:p,clock:clock});
}
fn rule(t:Transition,id:u32,ids:List<String>,names:List<String>)->m.Rule {
    let event=t.on.fold(fn(s)=>find(names,s),fn(unit)=>0);
    return m.Rule{id:id,label:id,origin:find(ids,t.from),target:find(ids,t.to),wildcard:t.from=="any",enabled:t.enabled,
        duration:t.duration,smooth:t.smooth,hasGate:t.gate!=None,exitTime:t.gate.fold(fn(v)=>v,fn(unit)=>0f64),on:event,conditions:[]};
}
fn validTransition(t:Transition,ids:List<String>,inputs:List<Input>)->Bool {
    return (t.from=="any"||find(ids,t.from)>0)&&(t.to=="exit"||find(ids,t.to)>0)&&e.gain(t.duration)&&
        t.gate.fold(fn(v)=>e.gain(v),fn(unit)=>true)&&t.on.fold(fn(v)=>e.nameOK(v),fn(unit)=>true)&&
        foldl(t.conditions,true,fn(v)=>fn(ok)=>ok&&validTest(inputs,v));
}
fn compile(layer:Layer,assets:List<Asset>,inputs:List<Input>)->Result<Program,String> {
    let ids=layer.states.map(fn(s)=>s.id);
    let entry=find(ids,layer.entry);
    if entry==0||!identifiers(ids)||find(ids,"exit")!=0 {return Err("Invalid animation state or entry");}
    let transitions=layer.transitions;
    if !foldl(transitions,true,fn(t)=>fn(ok)=>ok&&validTransition(t,ids,inputs)) {return Err("Invalid transition");}
    let names=transitions.map(fn(t)=>t.on.fold(fn(s)=>s,fn(unit)=>""));
    let exit=slot(State{..state("exit",""),clip:None},[],names)?;
    var slots:Buffer<Slot>=buffer([exit]);
    var error:String="";
    for s in layer.states {
        let result=slot(s,assets,names);
        if error=="" {error=result.fold(fn(v)=>"",fn(err)=>err);}
        slots=slots.push(result.fold(fn(v)=>v,fn(err)=>exit));
    }
    if error!="" {return Err(error);}
    let rules=transitions.map_indexed(fn(i)=>fn(t)=>rule(t,i+1,ids,names));
    return Ok(Program{timed:true,layer:layer,exit:exit,slots:slots.freeze(),rules:rules,entry:entry,run:m.initial(entry)});
}
fn start(a:Input)->Input {return if a.kind=="trigger" {Input{..a,value:0f64}} else {a};}
fn entryEvent(p:Program)->Event {
    return Event{layer:p.layer.id,state:p.layer.entry,prior:"",transition:"",time:0f64,kind:2,hit:None};
}
pub fn reset(g:Graph)->Graph {
    let layers=g.layers.map(fn(p)=>Program{..p,run:m.initial(p.entry)});
    return Graph{..g,inputs:g.defaults,layers:layers,events:layers.filter(fn(p)=>p.layer.enabled).map(fn(p)=>entryEvent(p)),
        output:e.reset(g.output.playback,g.output.bindings)};
}
fn catalog(assets:List<Asset>)->Bool {
    if !identifiers(assets.map(fn(a)=>a.source.clip.id)) {return false;}
    return foldl(assets,true,fn(a)=>fn(ok)=>ok&&e.prepare(a.events,a.source.clip.duration).fold(fn(v)=>true,fn(err)=>false));
}
pub fn create(assets:List<Asset>,layers:List<Layer>,inputs:List<Input>,routes:List<e.Route>)->Result<Graph,String> {
    if !catalog(assets)||length(layers)==0||!identifiers(layers.map(fn(l)=>l.id)) {return Err("Invalid clip or layer catalog");}
    if !identifiers(inputs.map(fn(a)=>a.id))||!foldl(inputs,true,fn(a)=>fn(ok)=>ok&&validInput(a)) {return Err("Invalid graph inputs");}
    let bindings=e.responses(routes)?;
    let clock=e.playback([],[],1f64,false,"once",1f64)?;
    var programs:Buffer<Program>=Buffer.empty();
    var error:String="";
    for l in layers {
        let p=compile(l,assets,inputs);
        if error=="" {error=p.fold(fn(v)=>"",fn(err)=>err);}
        let prior=programs;
        programs=p.fold(fn(v)=>prior.push(v),fn(err)=>prior);
    }
    if error!="" {return Err(error);}
    return Ok(reset(Graph{layers:programs.freeze(),inputs:[],defaults:inputs.map(fn(a)=>start(a)),events:[],output:e.reset(clock,bindings)}));
}
// Unlike an authored animationGraph, a machine without bindings, event
// transitions or named clip events uses the original linear blend clock.
fn needsClock(p:Program,names:List<String>)->Bool {
    let triggers=foldl(p.layer.transitions,false,fn(t)=>fn(found)=>found||t.on!=None);
    return foldl(p.layer.states,triggers,fn(s)=>fn(found)=>found||s.clip.fold(fn(id)=>find(names,id)!=0,fn(unit)=>false));
}
pub fn machine(assets:List<Asset>,layers:List<Layer>,inputs:List<Input>,bindings:Option<List<e.Route>>)->Result<Graph,String> {
    let graph=create(assets,layers,inputs,bindings.fold(fn(v)=>v,fn(unit)=>[]))?;
    let names=assets.filter(fn(a)=>length(a.events)>0).map(fn(a)=>a.source.clip.id);
    let timed=foldl(graph.layers,bindings!=None,fn(p)=>fn(found)=>found||needsClock(p,names));
    if timed {return Ok(graph);}
    return Ok(Graph{..graph,layers:graph.layers.map(fn(p)=>Program{..p,timed:false})});
}
fn write(g:Graph,id:String,value:f64)->Graph {
    return Graph{..g,inputs:g.inputs.map(fn(a)=>if a.id==id {Input{..a,value:value}} else {a})};
}
pub fn set(g:Graph,id:String,value:f64)->Result<Graph,String> {
    let a=input(g.inputs,id);
    if a.kind=="trigger"||!validInput(Input{..a,value:value}) {return Err("Not a settable input or invalid value");}
    return Ok(write(g,id,value));
}
pub fn fire(g:Graph,id:String)->Result<Graph,String> {
    if input(g.inputs,id).kind!="trigger" {return Err("Not a trigger");}
    return Ok(write(g,id,1f64));
}

pub fn current(p:Program)->String {return p.slots.at_or(p.run.state,p.exit).name;}
fn trigger(s:Slot,v:m.Event)->e.Trigger {
    let index=s.play.lane.rows.at_or(v.index,e.Entry{index:0,at:0f64}).index;
    let row=s.play.rows.at_or(index,e.named("",0f64));
    return e.Trigger{name:row.name,id:row.id.fold(fn(x)=>x,fn(unit)=>""),time:v.time,sourceTime:row.time,payload:row.payload,cycle:v.cycle};
}
fn event(p:Program,v:m.Event)->Event {
    let item=p.slots.at_or(v.state,p.exit);
    let prior=if v.kind==1 {p.slots.at_or(v.prior,p.exit).name} else {""};
    let label=if v.transition==0 {""} else {p.layer.transitions.at_or(v.transition-1,transition("","","")).id};
    return Event{layer:p.layer.id,state:item.name,prior:prior,transition:label,kind:v.kind,time:v.time,
        hit:if v.kind==0 {Some(trigger(item,v))} else {None}};
}
fn bindRule(p:Program,inputs:List<Input>,r:m.Rule)->m.Rule {
    let t=p.layer.transitions.at_or(r.id-1,transition("","",""));
    return m.Rule{..r,conditions:t.conditions.map(fn(test)=>condition(inputs,test))};
}
fn step(p:Program,inputs:List<Input>,dt:f64,span:m.Span)->m.Step {
    let layer=m.Layer{clips:p.slots.map(fn(v)=>v.clock),rules:p.rules.map(fn(r)=>bindRule(p,inputs,r))};
    return m.step(layer,p.run,p.timed,p.layer.enabled,dt,span);
}
fn sorted(rows:List<Event>)->List<Event> {
    let blank=Event{layer:"",state:"",prior:"",transition:"",kind:0,time:0f64,hit:None};
    return e.order(rows.map(fn(v)=>v.time)).map(fn(i)=>rows.at_or(i,blank));
}
fn output(g:Graph,end:f64,rows:List<Event>)->Result<e.Player,String> {
    let blank=e.Trigger{name:"",id:"",time:0f64,sourceTime:0f64,cycle:0f64,payload:None};
    let hits=rows.filter(fn(v)=>v.hit!=None).map(fn(v)=>v.hit.fold(fn(h)=>h,fn(unit)=>blank));
    let frame=e.respond(g.output,end,hits)?;
    if length(rows)-length(hits)+length(frame.notices)>e.budget() {return Err("Animation response budget exceeded");}
    return Ok(frame);
}
pub fn advance(g:Graph,dt:f64)->Result<Graph,String> {
    let clock=m.interval(g.output.time,dt);
    if !clock.valid {return Err("Invalid animation graph step");}
    var layers:Buffer<Program>=Buffer.empty();
    var rows:Buffer<Event>=Buffer.empty();
    var ok:Bool=true;
    for p in g.layers {
        if ok {
            let result=step(p,g.inputs,dt,m.Span{start:g.output.time,end:clock.end,emitted:rows.len()});
            ok=result.status==0;
            layers=layers.push(Program{..p,run:result.run});
            for v in result.events {rows=rows.push(event(p,v));}
        }
    }
    if !ok {return Err("Animation graph exceeds event or transition budget");}
    let immutable=rows.freeze();
    let ordered=sorted(immutable);
    let next=layers.freeze();
    let frame=output(g,clock.end,ordered)?;
    return Ok(finish(g,next,ordered,frame));
}
fn finish(g:Graph,layers:List<Program>,rows:List<Event>,frame:e.Player)->Graph {
    return Graph{..g,layers:layers,inputs:g.inputs.map(fn(a)=>start(a)),events:rows,output:frame};
}

record Sample {state:String,clip:String,time:f64,weight:f64,}
record Status {id:String,state:String,elapsed:f64,transition:Option<String>,samples:List<Sample>,}
fn sourceTime(slotValue:Slot,age:f64,timed:Bool)->f64 {
    let clock=slotValue.clock;
    if !timed {return m.sample_time(age,clock.speed,clock.loop,clock.duration);}
    let lane=slotValue.play.lane;
    return e.sample(age,slotValue.play.duration,lane.span,lane.rate,lane.reverse,lane.repeat);
}
fn contribution(s:Slot,age:f64,w:f64,timed:Bool)->List<Sample> {
    return s.source.fold(fn(src)=>[Sample{state:s.name,clip:src.clip.id,time:sourceTime(s,age,timed),weight:w}],fn(unit)=>[]);
}
fn status(p:Program)->Status {
    let fade=p.run.blend;
    let weights=m.weights(fade);
    let a=contribution(p.slots.at_or(fade.source,p.exit),fade.elapsed,weights.at_or(0,0f64),p.timed);
    let b=contribution(p.slots.at_or(p.run.state,p.exit),p.run.elapsed,weights.at_or(1,1f64),p.timed);
    let label:Option<String>=if fade.id==0 {None} else {Some(p.layer.transitions.at_or(fade.id-1,transition("","","")).id)};
    return Status{id:p.layer.id,state:current(p),elapsed:p.run.elapsed,transition:label,samples:a.concat(b)};
}
pub fn frame(g:Graph)->List<Status> {return g.layers.filter(fn(p)=>p.layer.enabled).map(fn(p)=>status(p));}
fn sample(slotValue:Slot,age:f64,timed:Bool)->Result<List<c.Value>,String> {
    let time=sourceTime(slotValue,age,timed);
    return slotValue.source.fold(fn(s)=>motion.sample(s,time,timed),fn(unit)=>Ok([]));
}
fn addChannel(list:List<m.Contribution>,values:List<c.Value>,key:c.Value,w:f64)->List<m.Contribution> {
    let v=c.get(values,key.part,key.channel,[]);
    if length(v)==0 {return list;}
    return list.concat([m.Contribution{weight:w,values:v}]);
}
fn channel(base:List<c.Value>,left:List<c.Value>,right:List<c.Value>,v:c.Value,w:List<f64>,timed:Bool)->c.Value {
    let first=addChannel([],left,v,w.at_or(0,0f64));
    let parts=addChannel(first,right,v,w.at_or(1,1f64));
    let rest=if timing.multiplies(v.channel) {1f64} else {0f64};
    let prior=c.get(base,v.part,v.channel,v.v.map(fn(x)=>rest));
    return c.Value{..v,v:m.combine(parts,prior,timed&&v.channel=="rot")};
}
fn mix(base:List<c.Value>,p:Program)->Result<List<c.Value>,String> {
    if !p.layer.enabled {return Ok(base);}
    let fade=p.run.blend;
    let left=sample(p.slots.at_or(fade.source,p.exit),fade.elapsed,p.timed)?;
    let right=sample(p.slots.at_or(p.run.state,p.exit),p.run.elapsed,p.timed)?;
    let weights=m.weights(fade);
    var keys:List<c.Value>=left;
    for v in right {keys=c.put(keys,v);}
    var out:List<c.Value>=base;
    for v in keys {out=c.put(out,channel(base,left,right,v,weights,p.timed));}
    return Ok(out);
}
pub fn pose(g:Graph)->Result<List<c.Value>,String> {
    var result:Result<List<c.Value>,String>=Ok([]);
    for p in g.layers {result=result.fold(fn(v)=>mix(v,p),fn(err)=>Err(err));}
    return result;
}
