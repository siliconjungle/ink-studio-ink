module Studio.SandServe;

import "rig.ink" as r;
import "sand_grid.ink" as g;
import "sand_state.ink" as st;
import "sand_runtime.ink" as runtime;
import "sand_draw.ink" as draw;
import "sand_tools.ink" as tools;

// KIT.sandbox.serve. The host owns the message port and timer. looping
// represents an outstanding callback, even if a newer run has lowered
// target below the current step before that callback starts.
record State {sim:st.State,plan:runtime.Plan,block:draw.State,target:u32,looping:Bool,}
record Stats {steps:u32,awake:u32,chunks:u32,flying:u32,}
record Reply {
    state:State,rows:List<u32>,data:List<f32>,unc:List<u32>,blasts:List<st.Blast>,stats:Stats,
}
pub fn init(spec:g.Spec,slots:u32)->State {
    return State{sim:st.snapshot(st.create(spec)),plan:runtime.prepare(spec),block:draw.create(slots),
        target:0,looping:false};
}
pub fn stats(s:State)->Stats {
    var active:u32=0;
    for v in s.sim.awake {if v!=0 {active=active+1;}}
    return Stats{steps:s.sim.cells.steps,awake:active,chunks:length(s.sim.awake),flying:length(s.sim.cells.flying)};
}
pub fn cast(s:State,spell:String,p:r.Point,o:tools.Options)->State {
    let sim=tools.cast(st.restore(s.sim),spell,p,o);
    return State{..s,sim:st.snapshot(sim)};
}

// Keep the live buffers through the whole slice. A continuation does
// not draw, consume dirty bits or report events until the next run.
fn advance(s:State,cap:u32)->State {
    let done=s.sim.cells.steps;
    if done>=s.target || cap==0 {return s;}
    let ticks=choose(s.target-done<cap,s.target-done,cap);
    let sim=runtime.advance(st.restore(s.sim),s.plan,ticks);
    return State{..s,sim:st.snapshot(sim)};
}
pub fn continueWorker(s:State,cap:u32)->State {
    if !s.looping {return s;}
    let next=advance(s,cap);
    return State{..next,looping:next.sim.cells.steps<next.target};
}

fn wireEvent(e:st.Blast)->st.Blast {
    let p=r.point(g.single(e.p.x),g.single(e.p.y),g.single(e.p.z));
    return st.Blast{p:p,radius:g.single(e.radius),power:g.single(e.power),push:e.push};
}
// Each entry in rows selects exactly 8192 floats in the transfer, even
// for a partial last row. The tail outside the input block stays zero.
fn transfer(block:draw.State,rows:List<u32>)->List<f32> {
    var out:Buffer<f32>=Buffer.empty();
    for i in rows {
        let part=draw.row(block,i);
        for word in part {out=out.push(word);}
        if length(part)<8192 {
            for k in 0..8192 {if k>=length(part) {out=out.push(0.0);}}
        }
    }
    return out.freeze();
}
fn reply(s:State)->Reply {
    let block=draw.draw(s.block,s.sim.cells,s.sim.stamp,s.sim.flyDirty);
    var dirty:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for flag in draw.rowsHit(block) {
        if flag!=0 {dirty=dirty.push(i);}
        i=i+1;
    }
    let rows=dirty.freeze();
    let sim=st.State{..st.afterDraw(s.sim),uncovered:[],events:[]};
    let next=State{..s,sim:sim,block:draw.clearRows(block)};
    return Reply{state:next,rows:rows,data:transfer(block,rows),unc:s.sim.uncovered,
        blasts:s.sim.events.map(fn(e)=>wireEvent(e)),stats:stats(next)};
}
pub fn run(s:State,t:f64)->Reply {
    let raw=s.sim.cells.spec.field.rate;
    let rate=choose(raw==0f64,30f64,raw);
    let target=u32_from_f64(floor(r.min(4294967295f64,r.max(0f64,t*rate)))).fold(fn(k)=>k,fn(e)=>0);
    let input=State{..s,target:target};
    let next=if s.looping {input} else {advance(input,1)};
    return reply(State{..next,looping:s.looping || next.sim.cells.steps<target});
}
pub fn local(s:State,target:u32,budget:u32)->Reply {
    return reply(advance(State{..s,target:target,looping:false},budget));
}
