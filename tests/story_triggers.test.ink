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

fn doc(id:String)->t.Document {
    let story=t.Story{id:"k",kind:"questlet",entry:"flight",rules:[t.on("k","start",source())]};
    return t.Document{id:id,stories:[story]};
}
fn test_document_registration_and_local_trigger_ownership()->Bool {
    let result=t.register([doc("z"),doc("book")],0.1f64,[],[]);
    let reg=result.fold(fn(v)=>v,fn(issue)=>None).fold(fn(v)=>v,fn(unit)=>t.Registry{plan:t.empty(),bindings:[]});
    let opened=t.advanceRegistered(reg,t.initial(reg.plan,[]),[event(1,1)],1,[]);
    let next=t.advanceRegistered(reg,opened.state,[event(2,1)],2,[]);
    return opened.starts.map(fn(s)=>s.info.key)==["book/k","z/k"] &&
        opened.starts.map(fn(s)=>s.info.stage)==["flight","flight"] &&
        opened.starts.map(fn(s)=>s.info.storyKind)==["questlet","questlet"] &&
        next.starts==[] && t.validate(reg.plan,next.state,2);
}
fn test_registry_rejects_duplicates_invalid_sources_and_budget_overflow()->Bool {
    let plain=t.Story{id:"k",kind:"questlet",entry:"flight",rules:[]};
    let bad=t.Story{..plain,rules:[t.on("k","start",t.Source{..source(),system:"other"})]};
    var many:List<t.Document>=[];
    for i in 0..33 {many=many.concat([doc("book")]);}
    return t.register(many,1f64,[],[])==Err("Expected up to 32 embedded story documents") &&
        t.register([doc("book"),doc("book")],1f64,[],[])==Err("Duplicate story document ID book") &&
        t.register([t.Document{id:"book",stories:[plain]}],1f64,[],[])==Ok(None) &&
        t.register([t.Document{id:"book",stories:[bad]}],1f64,[],[]).fold(fn(v)=>false,fn(issue)=>true) &&
        t.register([t.Document{id:"book",stories:[plain,plain]}],1f64,[],[])==Err("Invalid embedded story");
}

fn nested()->List<t.Test> {
    let colors=t.oneOf("/color",[t.text("","blue"),t.text("","amber")]);
    let high=[t.Test{op:"gte",expected:t.number("/count",3f64)}];
    let hidden=[t.Test{op:"exists",expected:t.text("/hidden","")}];
    return t.group("all",[t.group("any",[colors,high]),t.group("not",[hidden])]);
}
fn test_logical_conditions_membership_and_missing_field()->Bool {
    let query=t.Source{..source(),tests:nested()};
    let a=t.Event{..event(1,1),fields:[t.text("/color","amber")]};
    let b=t.Event{..event(1,2),fields:[t.text("/color","red"),t.number("/count",3f64)]};
    let c=t.Event{..event(1,3),fields:[t.Field{..t.text("/hidden",""),kind:"false"},t.number("/count",4f64)]};
    let d=t.Event{..event(1,4),fields:[t.text("/color","red")]};
    let plan=compile([t.on("book/k","start",query)]);
    let turn=t.advance(plan,t.initial(plan,[]),[c,d,b,a],1,[]);
    return t.validSource(query,[]) && [a,b,c,d].map(fn(e)=>t.matches(query,e))==[true,true,false,false] &&
        turn.starts.map(fn(s)=>s.evidence.events)==[[b.id]] && !t.matches(t.Source{..query,tests:t.oneOf("/color",[])},a);
}
fn test_condition_nesting_bound_and_malformed_groups()->Bool {
    var tests:List<t.Test>=source().tests;
    for i in 0..15 {tests=t.group("not",[tests]);}
    let tooDeep=t.group("not",[tests]);
    return t.validSource(t.Source{..source(),tests:tests},[]) &&
        !t.validSource(t.Source{..source(),tests:tooDeep},[]) &&
        !t.validSource(t.Source{..source(),tests:t.group("any",[])},[]) &&
        !t.validSource(t.Source{..source(),tests:t.group("not",[tests,tests])},[]);
}

fn test_scalar_equality_compares_the_active_value_only()->Bool {
    let rule=t.Source{..source(),tests:[t.equal(t.number("/data/score",3f64))]};
    let score=t.Field{..t.number("/data/score",3f64),text:"3.0"};
    let same=t.Event{..event(1,1),fields:[score]};
    let other=t.Event{..event(1,1),fields:[t.text("/data/score","3")]};
    return t.matches(rule,same) && !t.matches(rule,other);
}
