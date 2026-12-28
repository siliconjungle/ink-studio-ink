module Studio.SandServeTests;

import "../src/sand_serve.ink" as worker;
import "../src/sand_grid.ink" as g;
import "../src/sand_state.ink" as st;
import "../src/sand_tools.ink" as tools;
import "../src/rig.ink" as r;

// KIT.sandbox.serve from ee23e527, using a queued timer and a clock
// allowing two then four steps. One half-metre interior cell at index 13.
fn wall(room:g.Grid)->g.Grid {
    return g.Grid{..room,material:buffer(room.material).set(13,2).freeze(),
        baked:buffer(room.baked).set(13,1).freeze(),names:["air","wall","stone"]};
}
fn setup(baked:Bool)->Result<g.Spec,String> {
    let base=g.grid(r.zero(),r.point(0.5f64,0.5f64,0.5f64),0.5f64,None)?;
    let room=g.Grid{..base,rate:10f64};
    return g.spec(choose(baked,wall(room),room),None,[],[]);
}
fn middle()->r.Point {return r.point(0.25f64,0.25f64,0.25f64);}
fn quiet(q:worker.Reply)->Bool {
    return q.rows==[] && q.data==[] && q.unc==[] && q.blasts==[];
}
fn finish(s:worker.State)->Bool {
    let lower=worker.run(s,0.2f64);
    let request=worker.run(lower.state,0.7f64);
    let end=worker.run(worker.continueWorker(request.state,4),0.7f64);
    return lower.state.looping && lower.state.target==2 && request.stats.steps==3 && quiet(request) &&
        !end.state.looping && end.stats==worker.Stats{steps:7,awake:0,chunks:1,flying:0} && quiet(end);
}
fn schedule(spec:g.Spec)->Bool {
    let first=worker.run(worker.init(spec,1),0.65f64);
    if first.rows!=[0] || length(first.data)!=8192 || first.data.at_or(1,0.0)!= -100.0 ||
        first.data.at_or(17,1.0)!=0.0 || first.state.target!=6 || !first.state.looping {return false;}
    let queued=worker.run(first.state,0.72f64);
    if !quiet(queued) || queued.state.target!=7 || queued.stats.steps!=1 {return false;}
    let mid=worker.continueWorker(queued.state,2);
    return mid.looping && worker.stats(mid).steps==3 && finish(mid);
}
fn test_queued_retarget_and_continuation()->Bool {
    return setup(false).fold(fn(spec)=>schedule(spec),fn(e)=>false);
}

fn messages(spec:g.Spec,t:f64,steps:u32)->Bool {
    let first=worker.run(worker.init(spec,1),t);
    let dig=worker.cast(first.state,"dig",middle(),tools.defaults());
    let nova=worker.cast(dig,"nova",middle(),tools.defaults());
    let reply=worker.run(worker.continueWorker(nova,1),t);
    let blast=st.Blast{p:middle(),radius:1.5f64,power:1.600000023841858f64,push:true};
    return reply.unc==[13] && reply.blasts==[blast] && reply.stats.steps==steps &&
        reply.rows==[] && quiet(worker.run(reply.state,t));
}
fn test_uncover_and_float32_blast_delivered_once()->Bool {
    return setup(true).fold(fn(spec)=>messages(spec,0f64,0) && messages(spec,0.2f64,2),fn(e)=>false);
}

fn stone()->Result<g.Spec,String> {
    let base=g.grid(r.zero(),r.point(0.5f64,1f64,0.5f64),0.5f64,None)?;
    return g.spec(g.Grid{..wall(base),baked:base.baked},None,[],[]);
}
fn packed(spec:g.Spec)->Bool {
    let first=worker.run(worker.init(spec,544),0f64);
    let head:List<f32>=[0.22688235,0.23844117,0.27311766,3.0,0.09,0.0,0.0,7037283.0,0.09,0.0,0.09,0.0];
    if first.rows!=[0,1] || length(first.data)!=16384 || first.data.take(12)!=head {return false;}
    if first.data.at_or(8193,0.0)!= -100.0 || first.data.at_or(8705,1.0)!=0.0 {return false;}
    let hidden=worker.run(worker.cast(first.state,"dig",middle(),tools.defaults()),0f64);
    let gone=buffer(head).set(1,-100.0).set(3,0.0).freeze();
    return hidden.rows==[0] && length(hidden.data)==8192 && hidden.data.take(12)==gone &&
        quiet(worker.run(hidden.state,0f64));
}
fn test_partial_row_and_retired_splat()->Bool {
    return stone().fold(fn(spec)=>packed(spec),fn(e)=>false);
}

fn budget(spec:g.Spec)->Bool {
    let initial=worker.init(spec,1);
    let first=worker.local(initial,7,2);
    if first.stats.steps!=2 || first.state.looping || first.rows!=[0] {return false;}
    let paused=worker.local(first.state,7,0);
    let back=worker.local(paused.state,1,3);
    let end=worker.local(back.state,7,8);
    return paused.stats.steps==2 && back.stats.steps==2 && quiet(paused) && quiet(back) &&
        end.stats==worker.Stats{steps:7,awake:0,chunks:1,flying:0} && !end.state.looping;
}
fn test_local_budget_never_rewinds_or_schedules()->Bool {
    return setup(false).fold(fn(spec)=>budget(spec),fn(e)=>false);
}

fn standalone(spec:g.Spec)->Bool {
    let dig=worker.cast(worker.init(spec,1),"dig",middle(),tools.defaults());
    let nova=worker.cast(dig,"nova",middle(),tools.defaults());
    let shown=worker.present(nova);
    let opened=worker.uncovered(shown);
    let again=worker.uncovered(opened.state);
    let events=worker.blasts(again.state);
    let blast=st.Blast{p:middle(),radius:1.5f64,power:1.600000023841858f64,push:true};
    return shown.block.rows==[1] && opened.cells==[13] && again.cells==[] && events.events==[blast] &&
        worker.blasts(events.state).events==[] && worker.uncovered(worker.blasts(shown).state).cells==[13] &&
        worker.stats(worker.step(events.state))==worker.Stats{steps:1,awake:1,chunks:1,flying:0};
}
fn test_standalone_draw_leaves_uncovered_and_blast_reads_independent()->Bool {
    return setup(true).fold(fn(spec)=>standalone(spec),fn(e)=>false);
}
