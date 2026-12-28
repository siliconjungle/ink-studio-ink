module Studio.WorldCausalityTest;
import "../src/world_causality.ink" as c;
import "std:json" as json;

// Studio ee23e527e767bd90a47edc8a817c6774dbfd7a83 pu17-world-causality.
// initial: four inputs in order, one torch output initially different
// from its default, two held links sharing that default and one reducer.
fn settings()->c.Policy {return c.Policy{limit:3,inspection:false};}
fn pin(system:String,key:String)->c.Port {
    return c.Port{system:system,key:key,value:json.number("0"),initial:json.number("0"),events:false};
}
fn link(to:String)->c.Link {return c.Link{from:"torch/glow",to:to,delay:2,buffered:false,crossing:false};}
fn layout()->c.Layout {
    let hits=c.Port{..pin("gate","hits"),events:true,initial:json.array([])};
    let lamp=c.Port{..pin("torch","glow"),value:json.number("1")};
    return c.Layout{inputs:[pin("gate","key"),pin("guard","watch"),pin("gate","watch"),hits],outputs:[lamp],
        incoming:[link("guard/watch"),link("gate/watch"),c.Link{..link("gate/hits"),buffered:true}],
        systems:["torch","guard","gate"]};
}
fn start()->c.State {return c.initial(layout(),settings());}
fn context()->c.Context {
    return c.Context{world:"abbey",lineage:[c.Branch{fromTick:1,branch:"return"}],
        aliases:[c.Head{port:"lamp/light",ref:"torch/glow"}]};
}
fn test_policy_and_saved_reference_bounds()->Bool {
    return c.policy(false,None,false)==Ok(None) && c.policy(true,None,false)==Ok(Some(c.Policy{limit:2048,inspection:false})) &&
        c.policy(true,Some(1f64),true)==Ok(Some(c.Policy{limit:1,inspection:true})) &&
        c.policy(true,Some(1.25f64),false)==Err("Causality limit must be 1–20000") &&
        c.savedReference("c.99999999.9999999",99999999) && c.savedReference("omitted",0) &&
        !c.savedReference("c.2.0",1) && !c.savedReference("c.1.00",1) && !c.savedReference("c.01.0",1);
}
fn test_initial_delayed_defaults_survive_retention()->Bool {
    let s=start();
    let held=[["c.0.5"],["c.0.5"]];
    return s.nodes.map(fn(n)=>n.id)==["c.0.3","c.0.4","c.0.5"] && s.dropped==3f64 &&
        s.nodes.map(fn(n)=>n.category)==["input","output","default"] &&
        s.manual==[c.Bag{key:"gate/key",refs:["c.0.0"]}] &&
        s.delays==[c.Delay{key:"guard/watch",slots:held},c.Delay{key:"gate/watch",slots:held},
            c.Delay{key:"gate/hits",slots:[[],[]]}] && c.validate(s,0,layout(),settings())==Ok(s);
}
fn pulse()->Result<c.State,String> {
    let command=c.node("command","gate","scheduled-command",json.object([]));
    let t=c.add(c.begin(start(),1,settings()),command,[])?;
    let u=c.action(c.manual(t,"gate/key","c.1.0",false),"gate","c.1.0");
    let detail=json.object([json.Member{key:"body",value:json.text("latch")}]);
    let event=c.Node{..c.node("event","gate","unlocked",detail),event:"open",basis:"decision"};
    let final=c.add(u,event,["c.1.0","c.1.0","c.0.5"])?;
    return Ok(c.finish(final,layout()));
}
fn test_command_to_event_delay_and_deduplication()->Bool {
    let s=pulse().fold(fn(v)=>v,fn(e)=>start());
    let last=s.nodes.at_or(2,c.blank());
    return s.nodes.map(fn(n)=>n.id)==["c.0.5","c.1.0","c.1.1"] && s.dropped==5f64 &&
        last.parents==["c.1.0","c.0.5"] && s.actions==[c.Bag{key:"gate",refs:["c.1.0"]}] &&
        s.manual==[c.Bag{key:"gate/key",refs:["c.1.0"]}] &&
        s.delays.take(1)==[c.Delay{key:"guard/watch",slots:[["c.0.5"],["c.0.4"]]}] &&
        c.validate(s,1,layout(),settings())==Ok(s);
}
fn test_reject_invalid_forward_or_incomplete_checkpoint()->Bool {
    let s=start();
    let first=s.nodes.at_or(0,c.blank());
    let wrong=c.State{..s,nodes:[c.Node{..first,parents:["c.0.4"]}]};
    return c.validate(wrong,0,layout(),settings())==Err("Invalid saved causal node") &&
        c.validate(c.State{..s,inputs:[]},0,layout(),settings())==Err("Invalid saved causal references") &&
        c.validate(c.State{..s,delays:[]},0,layout(),settings())==Err("Invalid saved delayed causal references") &&
        c.add(c.begin(s,1,settings()),first,["c.1.0"])==Err("Invalid or forward causal reference");
}
fn cause(tick:u32,parents:List<String>)->c.Node {
    return c.Node{..c.node("decision","gate","step",json.object([])),tick:tick,id:c.ref(tick,0),parents:parents};
}
fn test_walk_keeps_shared_edges_and_only_one_gap_per_cause()->Bool {
    let rows=[cause(1,["c.0.0","omitted"]),cause(2,["c.1.0","c.0.0"]),cause(3,["c.2.0","c.1.0"])];
    let s=c.State{..start(),nodes:rows,dropped:1f64};
    let g=c.walk(s,["c.3.0"],3,3,context());
    let depth=c.walk(s,["c.3.0"],0,3,context());
    let budget=c.walk(s,["c.3.0"],3,1,context());
    return g.status=="partial" && g.nodes.map(fn(n)=>n.id)==["c.3.0","c.2.0","c.1.0"] &&
        g.edges.map(fn(e)=>e.cause)==["c.2.0","c.1.0","c.1.0","c.0.0","c.0.0","omitted"] &&
        g.gaps==[c.Gap{id:"c.0.0",reason:"retention"},c.Gap{id:"omitted",reason:"fan-in"}] &&
        depth.gaps.map(fn(v)=>v.reason)==["depth","depth"] && budget.gaps.map(fn(v)=>v.reason)==["node-budget","node-budget"];
}
fn test_branch_trace_alias_and_entity_filters()->Bool {
    let s=pulse().fold(fn(v)=>v,fn(e)=>start());
    let q=c.Query{..c.query("kind","unlocked",1),entity:"latch"};
    let byBeat=c.trace(s,context(),1,c.query("beatId","ink:beat:abbey/return/open",1));
    let byPort=c.trace(start(),context(),0,c.query("port","lamp/light",0));
    return byBeat.fold(fn(t)=>t.root=="c.1.1" && t.graph.status=="complete" && length(t.graph.nodes)==3,fn(e)=>false) &&
        c.trace(s,context(),1,q)==byBeat && byPort.map(fn(t)=>t.root)==Ok("c.0.4") &&
        c.trace(s,context(),1,c.Query{..q,entity:"bolt"})==Err("No matching retained cause") &&
        c.trace(s,context(),1,c.query("beatId","ink:public-beat:abbey/return/open",1))==Err("Causal trace needs a native beat ID");
}

// Five publications in one tick at retention two. The first 63 distinct
// parent IDs survive and one omission marker represents all excess inputs.
fn test_single_tick_retention_and_fan_in()->Bool {
    let empty=c.Layout{inputs:[],outputs:[],incoming:[],systems:["gate"]};
    let small=c.Policy{limit:2,inspection:false};
    let t=c.begin(c.initial(empty,small),1,small);
    let parents=buffer_fill(65,0).freeze().map_indexed(fn(i)=>fn(n)=>c.ref(0,i));
    var current:c.Tick=t;
    for i in 0..5 {
        current=c.add(current,cause(1,[]),parents).fold(fn(next)=>next,fn(e)=>t);
    }
    let end=c.finish(current,empty);
    let keys=end.nodes.at_or(1,c.blank()).parents;
    return end.dropped==3f64 && end.nodes.map(fn(row)=>row.id)==["c.1.3","c.1.4"] &&
        length(keys)==64 && keys.drop(62)==["c.0.62","omitted"] && c.validate(end,1,empty,small)==Ok(end);
}
