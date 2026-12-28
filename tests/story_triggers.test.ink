module Studio.StoryTriggerTests;

import "../src/story_triggers.ink" as t;

fn source()->t.Source {
    return t.Source{kind:"bell",system:"world",tests:[t.equal(t.text("/color","blue"))]};
}
fn event(tick:u32,seq:u32)->t.Event {
    return t.Event{id:t.Id{tick:tick,sequence:seq},kind:"bell",system:"world",fields:[t.text("/color","blue")]};
}
fn compile(rules:List<t.Rule>)->t.Plan {
    return t.compile(rules,0.1f64,[],["world/signal"]).fold(fn(plan)=>plan,fn(issue)=>t.empty());
}
fn repeated()->t.Rule {return t.Rule{..t.on("book/door","twice",source()),count:2,seconds:0.3f64};}
fn test_tick_rounding_and_budget()->Bool {
    return t.ticks(0.3f64,0.1f64,false)==Ok(3) && t.ticks(0.07f64,0.01f64,true)==Ok(7) &&
        t.ticks(0.399f64,0.1f64,false)==Ok(3) && t.ticks(0.301f64,0.1f64,true)==Ok(4) &&
        t.ticks(10000001f64,1f64,false).fold(fn(n)=>false,fn(issue)=>true);
}
fn test_invalid_trigger_definitions()->Bool {
    let r=repeated();
    let bad=t.Source{..source(),system:"missing"};
    return compile([r,r])==t.empty() && compile([t.Rule{..r,count:129}])==t.empty() &&
        compile([t.Rule{..r,count:1}])==t.empty() && compile([t.Rule{..r,seconds:0f64}])==t.empty() &&
        compile([t.on("K","no",bad)])==t.empty() && compile([t.watch("K","missing","world/unknown",[],0f64)])==t.empty();
}
fn test_event_window_cutoff_filter_order_and_restore()->Bool {
    let plan=compile([repeated()]);
    let initial=t.initial(plan,[]);
    let wrong=t.Event{..event(1,1),system:"other"};
    let red=t.Event{..event(1,2),fields:[t.text("/color","red")]};
    let first=t.advance(plan,initial,[wrong,red,event(1,3)],1,[]);
    let last=t.advance(plan,first.state,[event(4,1),event(4,2)],4,[]);
    let late=t.advance(plan,first.state,[event(5,1)],5,[]);
    let duplicate=t.advance(plan,last.state,[event(5,1),event(5,2)],5,[]);
    let evidence=t.Evidence{kind:"event",events:[event(1,3).id,event(4,1).id],since:0,ticks:0,field:""};
    let gate=plan.gates.at_or(0,t.Gate{rule:repeated(),window:0});
    return t.validate(plan,initial,0) && t.validate(plan,first.state,4) && !t.validate(plan,first.state,5) &&
        last.starts.map(fn(s)=>s.evidence)==[evidence] && t.validEvidence(gate,evidence,4) &&
        !t.validEvidence(gate,evidence,3) && t.validate(plan,last.state,4) &&
        length(late.starts)==0 && length(duplicate.starts)==0 && last.state==duplicate.state;
}
fn test_multiple_trigger_ids_and_stories_are_sorted()->Bool {
    let plan=compile([t.on("z","z",source()),t.on("a","z",source()),t.on("a","a",source()),repeated()]);
    let e=event(1,1);
    let turn=t.advance(plan,t.initial(plan,[]),[e],1,[]);
    let fast=t.publication(plan,[],e);
    return turn.starts==fast && fast.map(fn(s)=>s.activation.story)==["a","z"] &&
        fast.map(fn(s)=>s.activation.name)==["a","z"] && t.validate(plan,turn.state,1) &&
        length(turn.state.progress)==1 && length(t.publication(plan,["a","z"],event(2,1)))==0;
}
fn sample(value:f64)->List<t.Probe> {
    return [t.Probe{field:"world/signal",values:[t.number("",value)]}];
}
fn watched(key:String,seconds:f64)->t.Rule {
    return t.watch(key,"ready","world/signal",[t.Test{op:"gte",expected:t.number("",1f64)}],seconds);
}
fn test_hold_and_edge_after_an_unavailable_probe()->Bool {
    let plan=compile([watched("held",0.2f64),watched("edge",0f64)]);
    let initial=t.initial(plan,sample(1f64));
    let missing=t.advance(plan,initial,[],1,[]);
    let seen=t.advance(plan,missing.state,[],2,sample(2f64));
    let still=t.advance(plan,seen.state,[],3,sample(2f64));
    let fired=t.advance(plan,still.state,[],4,sample(2f64));
    let off=t.advance(plan,fired.state,[],5,sample(0f64));
    let edge=t.advance(plan,off.state,[],6,sample(1f64));
    let proof=t.Evidence{kind:"state",events:[],field:"world/signal",since:2,ticks:2};
    return t.validate(plan,initial,0) && t.validate(plan,missing.state,1) && t.validate(plan,still.state,3) &&
        !t.validate(plan,still.state,4) && length(seen.starts)==0 && length(still.starts)==0 &&
        fired.starts.map(fn(s)=>s.evidence)==[proof] && edge.starts.map(fn(s)=>s.activation.story)==["edge"] &&
        t.validate(plan,edge.state,6);
}

fn test_custom_clock_rounding_and_budget_message()->Bool {
    return t.ticksWith(0.25f64,0.1f64,fn(n)=>floor(n+0.5f64),"late")==Ok(3) &&
        t.ticksWith(0.3f64,0.1f64,fn(n)=>99f64,"late")==Ok(3) &&
        t.ticksWith(0.25f64,0.1f64,fn(n)=>n,"fractional")==Err("fractional") &&
        t.ticksWith(10000000.5f64,1f64,fn(n)=>ceil(n),"late")==Err("late") &&
        t.ticksWith(10000000.5f64,1f64,fn(n)=>floor(n),"late")==Ok(10000000);
}
fn test_checkpoint_source_resolves_only_its_story_and_trigger()->Bool {
    let plan=compile([repeated(),t.on("other","twice",source()),watched("clock",0.3f64)]);
    let evidence=t.Evidence{kind:"event",field:"",since:0,ticks:0,events:[event(2,0).id,event(3,2).id]};
    let row=t.Receipt{trigger:"twice",evidence:evidence};
    let state=t.Evidence{kind:"state",field:"world/signal",since:1,ticks:3,events:[]};
    let gate=t.Receipt{trigger:watched("clock",0.3f64).name,evidence:state};
    return t.validReceipt(plan,"book/door",Some(row),3) && !t.validReceipt(plan,"other",Some(row),3) &&
        !t.validReceipt(plan,"book/door",Some(t.Receipt{..row,trigger:"unknown"}),3) &&
        !t.validReceipt(plan,"book/door",None,3) && t.validReceipt(plan,"manual",None,3) &&
        !t.validReceipt(plan,"manual",Some(row),3) && t.validReceipt(plan,"clock",Some(gate),4) &&
        !t.validReceipt(plan,"clock",Some(gate),3) && !t.validReceipt(plan,"clock",Some(row),4);
}
