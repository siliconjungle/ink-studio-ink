module Studio.WorldTimedEventsTest;
import "../src/world_timed_events.ink" as t;
import "std:json" as json;

// pu186-world-timed-events.js ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// Run within(1,3,.25,{n:"s"},{sample:3,fraction:.75}), then select at
// 1.75 with .25 delay. A partial sample does not change occurrence time.
fn raw(n:String)->t.Event {return t.plain(json.object([json.Member{key:"n",value:json.text(n)}]));}
fn event(n:String,time:f64)->t.Event {
    return t.at(time,raw(n),t.coordinates()).fold(fn(e)=>e,fn(error)=>raw("invalid"));
}
fn dispatch()->Result<Bool,String> {
    let coords=t.Coordinates{sample:Some(3f64),fraction:Some(0.75f64)};
    let item=t.within(1f64,3f64,0.25f64,raw("s"),coords)?;
    let late=event("p",1.500000001f64);
    let manual=raw("manual");
    let q=t.select([item,late,manual],1.75f64,0.25f64)?;
    let due=q.ready.at_or(0,manual);
    let again=t.select([due],2f64,0.25f64)?;
    return Ok(q.pending==[late] && q.ready==[due,manual] && t.delivery(due)==Ok(Some(1.75f64)) &&
        t.timeOf(due)==Ok(Some(1.5f64)) && t.delivery(again.ready.at_or(0,manual))==Ok(Some(2f64)) &&
        due.timing.map(fn(s)=>s.coordinates)==Some(coords) && item!=due && t.delivery(manual)==Ok(None));
}
fn test_delays_preserve_occurrence_coordinates_and_pending()->Bool {return dispatch()==Ok(true);}
fn test_time_validation_and_exact_endpoints()->Bool {
    let sample=t.Coordinates{..t.coordinates(),sample:Some(3.5f64)};
    let e=event("a",3f64);
    let bad=t.Event{..e,timing:e.timing.map(fn(s)=>t.Stamp{..s,deliveryTime:Some(2f64)})};
    let foreign=t.Event{..bad,timing:bad.timing.map(fn(s)=>t.Stamp{..s,format:"animation"})};
    return t.withinTime(-1e308f64,1e308f64,1f64)==Ok(1e308f64) &&
        t.withinTime(-1e308f64,1e308f64,0f64)==Ok(-1e308f64) &&
        t.withinTime(0f64,1f64,1.1f64)==Err("Event fraction must be between zero and one") &&
        t.at(1f64,e,sample)==Err("Invalid timed event") && t.timeOf(foreign)==Ok(None) &&
        t.select([bad],4f64,0f64)==Err("Invalid timed event");
}
fn port(key:String,events:List<t.Event>)->t.Port {return t.Port{key:key,events:events};}
fn test_stable_ties_clamping_and_near_boundary()->Bool {
    let b=event("b",2f64);
    let x=event("x",1.0000000000000002f64);
    let z=event("z",0f64);
    let a=event("a",2f64);
    let y=event("y",1f64);
    let rows=t.boundaries([port("b",[b,x,z]),port("a",[a,y])],0.5f64,1.75f64);
    return t.select([x],1f64,0f64)==Ok(t.Selection{ready:[x],pending:[]}) &&
        rows==Ok([t.Boundary{time:0.5f64,ports:[port("b",[z])]},
            t.Boundary{time:1f64,ports:[port("a",[y]),port("b",[x])]},
            t.Boundary{time:1.75f64,ports:[port("b",[b]),port("a",[a])]}]);
}
fn test_budget_counts_boundaries_instead_of_events()->Bool {
    let events=buffer_fill(257,raw("hit")).freeze().map_indexed(fn(i)=>fn(v)=>event("hit",f64_from_u32(i)));
    let exact=t.boundaries([port("call",events)],0f64,255f64);
    return exact.map(fn(rows)=>length(rows))==Ok(256) &&
        t.boundaries([port("call",events)],0f64,256f64)==Err("Timed event boundary budget exceeded");
}
