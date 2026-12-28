module Studio.Sandbox;

import "rig.ink" as r;
import "splats_frames.ink" as splats;
import "animation_grid.ink" as grid;
import "render_budget.ink" as budget;
import "sand_grid.ink" as g;
import "sand_state.ink" as st;
import "sand_owners.ink" as owners;
import "sand_tools.ink" as tools;
import "sand_serve.ink" as engine;

// KIT.sandbox.attach, kq-sandbox.js ee23e527. The scene's original
// splats and the cellular renderer occupy disjoint rows of one texture.
// Only requests and dirty rows cross the worker boundary. The host
// supplies time, sends messages and delivers each blast to listeners.
record Options {slots:u32,worker:Bool,budget:u32,}
record Cast {spell:String,p:r.Point,o:tools.Options,}
record Request {ticket:u32,start:Option<g.Spec>,slots:u32,commands:List<Cast>,time:Option<f64>,}
record Packet {
    ticket:u32,rows:List<u32>,data:List<f32>,unc:List<u32>,blasts:List<st.Blast>,stats:engine.Stats,
}
record Worker {state:engine.State,reply:Option<Packet>,}
record Index {offsets:List<u32>,items:List<u32>,hidden:List<owners.Opacity>,}
record System {
    spec:g.Spec,options:Options,block:owners.Layout,initial:u32,tool:String,
    index:Index,origin:Option<f64>,sim:Option<engine.State>,stats:Option<engine.Stats>,
    started:Bool,busy:Bool,queue:List<Cast>,listeners:List<u32>,
}
record World {
    scene:splats.World,count:u32,sandbox:Option<g.Spec>,moving:Bool,rows:List<u32>,tool:String,
    system:Option<System>,ticket:u32,
}
record Update {world:World,post:Option<Request>,events:List<st.Blast>,}

pub fn world(scene:splats.World,spec:Option<g.Spec>)->World {
    return worldPrefix(scene,wrapping_shr(length(scene.data),4),spec);
}
// A packed scene can have spare capacity after its live count. Preserve
// the payload, then park all unclaimed slots when the stage takes over.
pub fn worldPrefix(scene:splats.World,count:u32,spec:Option<g.Spec>)->World {
    return World{scene:scene,count:count,sandbox:spec,moving:false,
        rows:[],tool:"",system:None,ticket:0};
}
pub fn options(inWindow:Bool)->Options {
    return Options{slots:0,worker:false,budget:choose(inWindow,3,4294967295)};
}
fn system(w:World,s:System)->World {return World{..w,system:Some(s)};}
fn idle(w:World)->Update {return Update{world:w,post:None,events:[]};}
fn begin(w:World,spec:g.Spec,o:Options)->Result<World,String> {
    if w.moving {return Err("sandbox: attach before anything else sets the world moving");}
    if w.count>268034048 || (length(w.scene.data)&15)!=0 || length(w.scene.data)<w.count*16 {
        return Err("Invalid packed splat count");
    }
    let block=owners.layout(w.count,spec.field.n,o.slots);
    if length(w.scene.data)>block.count*16 {return Err("Invalid packed splat count");}
    let data=owners.initialize(buffer(w.scene.data),w.count,block).freeze();
    let scene=splats.World{..w.scene,data:data,base:data};
    let index=Index{offsets:[],items:[],hidden:[]};
    let s=System{spec:spec,options:o,block:block,initial:w.count,tool:spec.field.tool,
        index:index,origin:None,sim:None,stats:None,started:false,busy:false,queue:[],listeners:[]};
    let rows:Buffer<u32>=buffer_fill(wrapping_shr(block.count,9),0);
    return Ok(World{..w,scene:scene,count:block.count,moving:true,rows:rows.freeze(),
        tool:spec.field.tool,system:Some(s)});
}
// KIT.sandbox.attach
pub fn attach(w:World,o:Options)->Result<World,String> {
    return w.sandbox.fold(fn(spec)=>begin(w,spec,o),fn(unit)=>Ok(w));
}
pub fn clearRows(w:World)->World {
    let rows:Buffer<u32>=buffer_fill(length(w.rows),0);
    return World{..w,rows:rows.freeze()};
}

fn running(s:System)->engine.State {
    return s.sim.fold(fn(value)=>value,fn(unit)=>engine.init(s.spec,s.block.slots));
}
fn issue(w:World,s:System,c:Cast)->World {
    if s.options.worker && s.started {return system(w,System{..s,queue:s.queue.concat([c])});}
    let value=engine.cast(running(s),c.spell,c.p,c.o);
    return system(w,System{..s,sim:Some(value)});
}
pub fn cast(w:World,spell:String,p:r.Point,o:tools.Options)->World {
    let command=Cast{spell:spell,p:p,o:o};
    return w.system.fold(fn(s)=>issue(w,s,command),fn(unit)=>w);
}
fn touch(w:World,p:r.Point,s:System)->World {
    let tool=if w.tool!="" {w.tool} else {if s.tool!="" {s.tool} else {"flame"}};
    return issue(w,s,Cast{spell:tool,p:p,o:tools.defaults()});
}
pub fn poke(w:World,hit:Option<r.Point>)->World {
    return hit.fold(fn(p)=>w.system.fold(fn(s)=>touch(w,p,s),fn(unit)=>w),fn(unit)=>w);
}
record Tap {world:World,hit:Option<grid.Target>,}
pub fn pick(w:World,origin:r.Point,direction:r.Point)->Option<grid.Target> {
    if w.system==None {return None;}
    return grid.pickPacked(w.scene.data,w.count,w.scene.bid,origin,direction,0.16f64);
}
pub fn pokeRay(w:World,origin:r.Point,direction:r.Point)->Tap {
    let hit=pick(w,origin,direction);
    return Tap{world:hit.fold(fn(h)=>poke(w,Some(h.p)),fn(unit)=>w),hit:hit};
}

// Keep stable listener ids in the scene so the host can supply callbacks
// without storing closures in worker messages or scene snapshots.
pub fn onBlast(w:World,id:u32)->World {
    return w.system.fold(fn(s)=>system(w,System{..s,listeners:s.listeners.concat([id])}),fn(unit)=>w);
}
pub fn deliver<T>(frame:Update,initial:T,notify:fn(T,u32,st.Blast)->T)->T {
    let listeners=frame.world.system.fold(fn(s)=>s.listeners,fn(u)=>[]);
    var value:T=initial;
    for blast in frame.events {
        for id in listeners {value=notify(value,id,blast);}
    }
    return value;
}

// The stage batches 512-slot rows across at most one clean row. A
// failed upload retains the failed range and every subsequent one.
record Upload {world:World,completed:List<budget.Span>,error:Option<String>,}
pub fn upload(w:World,write:fn(budget.Span)->Option<String>)->Upload {
    let result=budget.submitRows(w.rows,1,write);
    return Upload{world:World{..w,rows:result.rows},completed:result.completed,error:result.error};
}

// Restore the editable and rest copies together. Only the solid's
// opacity changes here. The stage can still animate other attributes.
fn reopen(t:Index)->owners.State {
    return owners.State{ownAt:t.offsets,ownList:t.items,hidden:buffer(t.hidden)};
}
fn solid(w:World,s:System,d:owners.Delta)->World {
    let t=Index{offsets:d.state.ownAt,items:d.state.ownList,hidden:d.state.hidden.freeze()};
    let next=system(w,System{..s,index:t});
    if length(d.writes)==0 {return next;}
    let data=owners.apply(buffer(w.scene.data),d.writes).freeze();
    let base=owners.apply(buffer(w.scene.base),d.writes).freeze();
    var rows:Buffer<u32>=buffer(w.rows);
    for i in d.rows {rows=rows.set(i,1);}
    return World{..next,scene:splats.World{..w.scene,data:data,base:base},rows:rows.freeze()};
}
fn cover(w:World,s:System,unc:List<u32>)->World {
    if length(unc)==0 {return system(w,s);}
    let d=owners.handOver(reopen(s.index),s.spec.field,w.scene.data,s.initial,unc);
    return solid(w,s,d);
}
fn reset(w:World,s:System)->World {
    let d=owners.dispose(reopen(s.index));
    let fresh=System{..s,started:false,busy:false,origin:None,queue:[],sim:None,stats:None};
    return solid(World{..w,ticket:w.ticket+1},fresh,d);
}
pub fn dispose(w:World)->World {
    return w.system.fold(fn(s)=>reset(w,s),fn(unit)=>w);
}

// Rows in the message are relative to the simulation's block. An old
// worker can finish after a scene has reset, so identify each requested
// frame before touching the world or delivering any events.
fn valid(s:System,p:Packet)->Bool {
    let limit=wrapping_shr(s.block.slots,9);
    if length(p.rows)>limit || length(p.data)!=length(p.rows)*8192 {return false;}
    var next:u32=0;
    var ordered:Bool=true;
    for row in p.rows {
        ordered=ordered && row>=next && row<limit;
        next=row+1;
    }
    return ordered;
}
fn transfer(w:World,s:System,p:Packet)->World {
    if length(p.rows)==0 {return w;}
    var data:Buffer<f32>=buffer(w.scene.data);
    var dirty:Buffer<u32>=buffer(w.rows);
    var k:u32=0;
    for row in p.rows {
        let dest=s.block.row0+row;
        dirty=dirty.set(dest,1);
        for j in 0..8192 {
            data=data.set(dest*8192+j,p.data.at_or(k+j,0.0));
        }
        k=k+8192;
    }
    return World{..w,scene:splats.World{..w.scene,data:data.freeze()},rows:dirty.freeze()};
}
fn submit(w:World,s:System,p:Packet)->Update {
    let next=System{..s,busy:false,stats:Some(p.stats)};
    let scene=cover(transfer(w,next,p),next,p.unc);
    return Update{world:scene,post:None,events:p.blasts};
}
fn accept(w:World,s:System,p:Packet)->Update {
    if !s.busy || p.ticket!=w.ticket {return idle(w);}
    if !valid(s,p) {return idle(system(w,System{..s,busy:false}));}
    return submit(w,s,p);
}
pub fn receive(w:World,p:Packet)->Update {
    return w.system.fold(fn(s)=>accept(w,s,p),fn(unit)=>idle(w));
}
fn packet(v:engine.Reply,ticket:u32)->Packet {
    return Packet{ticket:ticket,rows:v.rows,data:v.data,unc:v.unc,blasts:v.blasts,stats:v.stats};
}
fn run(s:engine.State,time:f64,ticket:u32)->Worker {
    let response=engine.run(s,time);
    return Worker{state:response.state,reply:Some(packet(response,ticket))};
}
fn dispatch(s:engine.State,msg:Request)->Worker {
    var sim:engine.State=s;
    for c in msg.commands {sim=engine.cast(sim,c.spell,c.p,c.o);}
    return msg.time.fold(fn(t)=>run(sim,t,msg.ticket),fn(unit)=>Worker{state:sim,reply:None});
}
// On the other side of a worker port, a batch always applies queued
// tools in order, even during a pending frame. The platform can call
// engine.continueWorker between messages while state.looping is true.
pub fn serve(prior:Option<engine.State>,msg:Request)->Option<Worker> {
    let start:Option<engine.State>=msg.start.fold(fn(spec)=>Some(engine.init(spec,msg.slots)),fn(unit)=>prior);
    return start.fold(fn(s)=>Some(dispatch(s,msg)),fn(unit)=>None);
}
fn post(w:World,s:System,t:f64)->Update {
    if s.busy && length(s.queue)==0 {return idle(w);}
    let ticket=if s.busy {w.ticket} else {w.ticket+1};
    let msg=Request{ticket:ticket,slots:s.block.slots,commands:s.queue,
        start:if s.started {None} else {Some(s.spec)},time:if s.busy {None} else {Some(t)}};
    let next=system(World{..w,ticket:ticket},System{..s,started:true,busy:true,queue:[],sim:None});
    return Update{world:next,post:Some(msg),events:[]};
}
fn step(w:World,s:System,time:f64)->Update {
    let origin=s.origin.fold(fn(first)=>first,fn(unit)=>time);
    let elapsed=time-origin;
    let next=System{..s,origin:Some(origin)};
    if s.options.worker {return post(w,next,elapsed);}
    let rate=if s.spec.field.rate==0f64 {30f64} else {s.spec.field.rate};
    let target=u32_from_f64(floor(r.min(4294967295f64,r.max(0f64,elapsed*rate)))).fold(fn(v)=>v,fn(e)=>0);
    let reply=engine.local(running(s),target,s.options.budget);
    return submit(w,System{..next,started:true,sim:Some(reply.state)},packet(reply,w.ticket));
}
pub fn update(w:World,time:f64)->Update {
    if !is_finite(time) {return idle(w);}
    return w.system.fold(fn(s)=>step(w,s,time),fn(unit)=>idle(w));
}
