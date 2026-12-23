module StudioAnimationMachine;
import "animation_events.ink" as events;
import "animation_raised.ink" as raised;
import "js_math.ink" as math;
import "js_number.ink" as number;

// Slot zero denotes exit for state IDs, and absence for transitions and
// named cues. Identifiers point back into the host's editable catalog.
record Cue {name:u32,at:f64,}
record Clip {duration:f64,speed:f64,span:f64,loop:Bool,cues:List<Cue>,}
record Condition {op:String,actual:u32,expected:u32,value:f64,threshold:f64,}
record Rule {
    id:u32,label:u32,origin:u32,target:u32,wildcard:Bool,enabled:Bool,
    duration:f64,smooth:Bool,hasGate:Bool,exitTime:f64,on:u32,conditions:List<Condition>,
}
record Choice {rule:Rule,active:Bool,pulse:Bool,}
record Layer {clips:List<Clip>,rules:List<Rule>,}
record Fade {
    id:u32,source:u32,elapsed:f64,time:f64,duration:f64,smooth:Bool,entered:f64,started:f64,
}
record Run {state:u32,elapsed:f64,entered:f64,index:u32,cycle:f64,pending:u32,blend:Fade,}
record Event {kind:u32,state:u32,prior:u32,transition:u32,time:f64,index:u32,cycle:f64,}
record Step {run:Run,events:List<Event>,status:u32,}
record Interval {valid:Bool,end:f64,}

fn empty_fade()->Fade {
    return Fade{id:0,source:0,elapsed:0f64,time:0f64,duration:0f64,smooth:false,entered:0f64,started:0f64};
}
pub fn initial(id:u32)->Run {
    return Run{state:id,elapsed:0f64,entered:0f64,index:0,cycle:0f64,pending:0,blend:empty_fade()};
}
pub fn interval(now:f64,dt:f64)->Interval {
    let end=now+dt;
    return Interval{valid:dt>=0f64&&is_finite(dt)&&is_finite(end),end:end};
}
fn no_choice()->Choice {
    let rule=Rule{id:0,label:0,origin:0,target:0,wildcard:false,enabled:false,duration:0f64,smooth:false,
        hasGate:false,exitTime:0f64,on:0,conditions:[]};
    return Choice{rule:rule,active:false,pulse:false};
}
fn clip(clips:List<Clip>,state:u32)->Clip {
    return clips.at_or(state,Clip{duration:1f64,speed:1f64,span:math.infinity(),loop:false,cues:[]});
}
// Tokens retain strict JS equality for object, string and boolean inputs.
// The host reserves token one for true. Relational operators use numbers.
fn holds(c:Condition)->Bool {
    if c.op=="fired" {return c.actual==1;}
    if c.op=="eq" {return c.actual==c.expected;}
    if c.op=="ne" {return c.actual!=c.expected;}
    if c.op=="gt" {return c.value>c.threshold;}
    if c.op=="ge" {return c.value>=c.threshold;}
    if c.op=="lt" {return c.value<c.threshold;}
    if c.op=="le" {return c.value<=c.threshold;}
    return false;
}
fn evaluate(rule:Rule)->Choice {
    var ok:Bool=rule.enabled;
    var pulse:Bool=false;
    for c in rule.conditions {
        ok=ok&&holds(c);
        pulse=pulse||c.op=="fired";
    }
    return Choice{rule:rule,active:ok,pulse:pulse};
}
fn matches(choice:Choice,state:u32,pulse:Bool)->Bool {
    let t=choice.rule;
    let source=t.origin==state||(t.wildcard&&t.target!=state);
    return choice.active&&state!=0&&source&&(pulse||!choice.pulse);
}
fn enter(r:Run,t:Rule,at:f64)->Run {
    let fade=if number.truthy(t.duration) {
        Fade{id:t.label,source:r.state,elapsed:r.elapsed,time:0f64,duration:t.duration,smooth:t.smooth,
            entered:r.entered,started:at}
    } else {empty_fade()};
    return Run{state:t.target,elapsed:0f64,entered:at,index:0,cycle:0f64,pending:0,blend:fade};
}
fn transition(r:Run,t:Rule,at:f64)->Event {
    return Event{kind:1,state:t.target,prior:r.state,transition:t.label,time:at,index:0,cycle:0f64};
}
fn arrived(t:Rule,at:f64)->Event {
    let kind:u32=if t.target==0 {3} else {2};
    return Event{kind:kind,state:t.target,prior:0,transition:0,time:at,index:0,cycle:0f64};
}

// A legacy graph takes at most one transition per step. When an exit
// threshold lies inside the interval, the overshoot belongs to the target.
fn eligible(r:Run,s:Clip,rules:List<Choice>)->Rule {
    var next:Choice=no_choice();
    if r.blend.id!=0 {return next.rule;}
    for choice in rules {
        let t=choice.rule;
        if next.rule.id==0&&matches(choice,r.state,true)&&
           (!t.hasGate||r.elapsed*math.abs(s.speed)>=s.duration*t.exitTime) {
            next=choice;
        }
    }
    return next.rule;
}
fn age(r:Run,dt:f64)->Run {
    let b=r.blend;
    let updated=if b.id==0||b.time+dt>=b.duration {empty_fade()}
        else {Fade{..b,time:b.time+dt,elapsed:b.elapsed+dt}};
    return Run{..r,elapsed:r.elapsed+dt,blend:updated};
}
fn simple_transition(r:Run,t:Rule,carry:f64)->Step {
    let next=age(enter(r,t,0f64),carry);
    return Step{run:next,events:[transition(r,t,0f64),arrived(t,0f64)],status:0};
}
fn legacy(start:Run,s:Clip,rules:List<Choice>,dt:f64)->Step {
    let first=eligible(start,s,rules);
    if first.id!=0 {return simple_transition(start,first,dt);}
    let r=age(start,dt);
    let second=eligible(r,s,rules);
    if second.id==0 {return Step{run:r,events:[],status:0};}
    let threshold=if second.hasGate {s.duration*second.exitTime/math.abs(s.speed)} else {r.elapsed};
    let carry=math.max(0f64,math.min(dt,r.elapsed-math.max(start.elapsed,threshold)));
    return simple_transition(Run{..r,elapsed:r.elapsed-carry},second,carry);
}

record Span {start:f64,end:f64,emitted:u32,}
record Tick {run:Run,at:f64,out:Buffer<Event>,used:Bool,done:Bool,status:u32,}
record Group {run:Run,out:Buffer<Event>,names:Buffer<u32>,status:u32,}
fn advance_to(r:Run,at:f64)->Run {
    let b=r.blend;
    let fade=if b.id==0||events.due(b.started+b.duration,at) {empty_fade()}
        else {Fade{..b,elapsed:at-b.entered,time:at-b.started}};
    return Run{..r,elapsed:at-r.entered,blend:fade};
}
fn next_cue(r:Run,s:Clip)->f64 {
    if r.index>=length(s.cues) {return math.infinity();}
    let cue=s.cues.at_or(r.index,Cue{name:0,at:0f64});
    return r.entered+events.event_time(cue.at,s.span,r.cycle);
}
fn collect(g:Group,s:Clip,at:f64,used:u32)->Group {
    if used+g.out.len()>=events.budget() {return Group{..g,status:2};}
    let r=g.run;
    let cue=s.cues.at_or(r.index,Cue{name:0,at:0f64});
    let event=Event{kind:0,state:r.state,prior:0,transition:0,time:at,index:r.index,cycle:r.cycle};
    let wrap=r.index+1==length(s.cues)&&s.loop;
    let next=Run{..r,index:if wrap {0} else {r.index+1},cycle:if wrap {r.cycle+1f64} else {r.cycle}};
    return Group{run:next,out:g.out.push(event),names:g.names.push(cue.name),
        status:if next.cycle>9007199254740991f64 {4} else {0}};
}
fn gather(t:Tick,s:Clip,used:u32)->Group {
    let at=t.at;
    let start=Group{run:advance_to(t.run,at),out:t.out,names:Buffer.empty(),status:0};
    return repeat_until(events.budget()+1,start,
        fn(g)=>g.status!=0||!events.due(next_cue(g.run,s),at),
        fn(i)=>fn(g)=>collect(g,s,at,used));
}
fn gate(rule:Rule,r:Run,s:Clip)->f64 {
    if !rule.hasGate||rule.exitTime==0f64 {return r.entered;}
    return r.entered+s.duration*rule.exitTime/math.abs(s.speed);
}
fn signaled(t:Rule,r:Run,names:List<u32>)->Bool {
    if t.on==0 {return r.blend.id==0;}
    if r.pending==t.id {return true;}
    return foldl(names,false,fn(name)=>fn(found)=>found||t.on==name);
}
fn decision(r:Run,s:Clip,rules:List<Choice>,names:List<u32>,at:f64,pulse:Bool)->Choice {
    var next:Choice=no_choice();
    for choice in rules {
        let rule=choice.rule;
        if next.rule.id==0&&matches(choice,r.state,pulse)&&events.due(gate(rule,r,s),at)&&signaled(rule,r,names) {
            next=choice;
        }
    }
    return next;
}
fn boundary(r:Run,s:Clip,rules:List<Choice>,at:f64,end:f64)->f64 {
    let first=math.min(end,next_cue(r,s));
    if r.blend.id!=0 {return math.min(first,r.blend.started+r.blend.duration);}
    var next:f64=first;
    for choice in rules {
        if choice.rule.on==0&&matches(choice,r.state,false) {
            let time=gate(choice.rule,r,s);
            if !events.due(time,at) {next=math.min(next,time);}
        }
    }
    return next;
}
fn cross(t:Tick,c:Choice,prior:u32)->Tick {
    if prior+t.out.len()+2>events.budget() {return Tick{..t,status:3};}
    let first=t.out.push(transition(t.run,c.rule,t.at));
    let second=first.push(arrived(c.rule,t.at));
    return Tick{..t,run:enter(t.run,c.rule,t.at),out:second,used:t.used||c.pulse};
}
fn iteration(t:Tick,clips:List<Clip>,rules:List<Choice>,span:Span)->Tick {
    let at=t.at;
    let used=t.used;
    let s=clip(clips,t.run.state);
    let g=gather(t,s,span.emitted);
    if g.status!=0 {return Tick{run:g.run,at:at,out:g.out,used:used,done:false,status:g.status};}
    let c=decision(g.run,s,rules,g.names.freeze(),at,at==span.start&&!used);
    let blending=g.run.blend.id!=0;
    let pending=if blending {if g.run.pending!=0 {g.run.pending} else {c.rule.id}} else {0};
    let r=Run{..g.run,pending:pending};
    let tick=Tick{run:r,at:at,out:g.out,used:used,done:false,status:0};
    if !blending&&c.rule.id!=0 {return cross(tick,c,span.emitted);}
    if at==span.end {return Tick{..tick,done:true};}
    return Tick{..tick,at:boundary(r,s,rules,at,span.end)};
}
fn timed(r:Run,clips:List<Clip>,rules:List<Choice>,span:Span)->Step {
    let start=Tick{run:r,at:span.start,out:Buffer.empty(),used:false,done:false,status:0};
    let last=repeat_until(events.budget(),start,fn(t)=>t.done||t.status!=0,
        fn(i)=>fn(t)=>iteration(t,clips,rules,span));
    if !last.done {
        let status=if last.status==0 {1} else {last.status};
        return Step{run:r,events:[],status:status};
    }
    return Step{run:last.run,events:last.out.freeze(),status:0};
}
fn paused(r:Run,dt:f64)->Run {
    let b=r.blend;
    let blend=if b.id==0 {b} else {Fade{..b,entered:b.entered+dt,started:b.started+dt}};
    return Run{..r,entered:r.entered+dt,blend:blend};
}
pub fn step(layer:Layer,r:Run,withEvents:Bool,enabled:Bool,dt:f64,span:Span)->Step {
    if !enabled {return Step{run:if withEvents {paused(r,dt)} else {r},events:[],status:0};}
    let rules=layer.rules.map(fn(t)=>evaluate(t));
    if withEvents {return timed(r,layer.clips,rules,span);}
    return legacy(r,clip(layer.clips,r.state),rules,dt);
}

pub fn sample_time(elapsed:f64,speed:f64,loop:Bool,duration:f64)->f64 {
    let age=elapsed*math.abs(speed);
    let local=if loop {number.remainder(age,duration)} else {math.min(duration,age)};
    return if speed<0f64 {duration-local} else {local};
}
pub fn weights(blend:Fade)->List<f64> {
    let u=if blend.id==0 {1f64} else {math.min(1f64,blend.time/blend.duration)};
    let w=if blend.smooth {u*u*(3f64-2f64*u)} else {u};
    return [1f64-w,w];
}
record Contribution {weight:f64,values:List<f64>,}
fn coordinate(input:List<Contribution>,i:u32,base:f64,rest:f64,angle:Bool)->f64 {
    let anchor=if angle&&rest==0f64 {input.at_or(0,Contribution{weight:0f64,values:[]}).values.at_or(i,0f64)}
        else {base};
    var value:f64=if angle {anchor} else {base*rest};
    for part in input {
        let x=part.values.at_or(i,0f64);
        let delta=if angle {raised.short_angle(anchor,x)} else {x};
        value=value+delta*part.weight;
    }
    return value;
}
pub fn combine(input:List<Contribution>,base:List<f64>,angle:Bool)->List<f64> {
    let sum=foldl(input,0f64,fn(p)=>fn(total)=>total+p.weight);
    let rest=math.max(0f64,1f64-sum);
    return base.map_indexed(fn(i)=>fn(x)=>coordinate(input,i,x,rest,angle));
}
