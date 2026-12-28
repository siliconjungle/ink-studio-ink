module Studio.SandStageTests;

import "../src/sandbox.ink" as box;
import "../src/sand_grid.ink" as g;
import "../src/sand_tools.ink" as tools;
import "../src/sand_state.ink" as state;
import "../src/sand_serve.ink" as engine;
import "../src/splats_frames.ink" as frames;
import "../src/animation_grid.ink" as grid;
import "../src/render_budget.ink" as budget;
import "../src/rig.ink" as r;

// k1-stage.js, kq-sandbox.js and frame-budget.js at ee23e527.
// A wooden sphere has four live slots and a fifth reserved slot. The
// first visible opaque splat is offset from the ray by 0.078125 metres.
fn eye()->r.Point {return r.point(0.375f64,0.375f64,-1f64);}
fn center()->r.Point {return r.point(0.375f64,0.375f64,0.375f64);}
fn slot(x:f32,y:f32,z:f32,a:f32,tag:f32)->List<f32> {
    return [x,y,z,a,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,tag];
}
fn scene()->frames.World {
    let front=slot(0.375,0.375,0.125,0.5,42.0).concat(slot(0.375,-51.0,0.25,1.0,43.0));
    let beam=slot(0.453125,0.375,0.375,3.0,44.0).concat(slot(0.375,0.375,0.625,3.0,45.0));
    let spare=slot(0.375,0.375,0.02,3.0,46.0);
    return frames.World{..frames.world(front.concat(beam).concat(spare)),bid:[11,19,29,35]};
}
fn distance(p:r.Point)->f64 {
    let d=r.sub(p,center());
    return sqrt(r.dot(d,d))-0.19f64;
}
fn timber()->Result<g.Grid,String> {
    let raw=g.grid(r.zero(),r.point(0.75f64,0.75f64,0.75f64),0.25f64,None)?;
    return g.walls(raw,fn(p)=>distance(p),None,fn(p)=>"wood");
}
fn spec()->Result<g.Spec,String> {
    let wood=timber()?;
    return g.spec(g.Grid{..wood,seed:379f64,tool:"bolt"},None,[],[]);
}
fn attach(q:g.Spec,worker:Bool)->Result<box.World,String> {
    return box.attach(box.worldPrefix(scene(),4,Some(q)),box.Options{slots:512,worker:worker,budget:3});
}
fn original()->grid.Target {return grid.Target{index:2,t:1.375f64,p:center(),part:29};}
fn test_packed_pick_uses_live_prefix_solid_threshold_and_first_tie()->Bool {
    let w=scene();
    let d=r.identity().z;
    let a=grid.pickPacked(w.data,4,w.bid,eye(),d,0f64);
    let b=grid.pickPacked(w.data,4,w.bid,eye(),d,0.078125f64);
    let c=grid.pickPacked(w.data.take(48).concat(slot(0.375,0.375,0.375,1.0,45.0)),4,w.bid,eye(),d,0f64);
    let hidden=grid.pickPacked(w.data,2,w.bid,r.point(0.375f64,-51f64,0f64),d,0f64);
    return a==Some(original()) && b.fold(fn(h)=>h.index==3,fn(u)=>false) && c==a && hidden==None &&
        grid.pickPacked(w.data,4,w.bid,eye(),r.scale(d,-1f64),0f64)==None;
}
fn test_attachment_rejects_live_prefix_past_source_end()->Bool {
    return spec().fold(fn(q)=>box.attach(box.worldPrefix(scene(),6,Some(q)),box.options(true)).fold(
        fn(w)=>false,fn(e)=>e=="Invalid packed splat count"),fn(e)=>false);
}
fn test_retry_only_unacknowledged_uploads_with_one_clean_row_gap()->Bool {
    let w=box.World{..box.world(scene(),None),rows:[1,0,1,0,0,1,0,1]};
    let a=box.upload(w,fn(run)=>if run.start==5 {Some("full")} else {None});
    let b=box.upload(a.world,fn(run)=>None);
    return a.error==Some("full") && a.completed==[budget.Span{start:0,end:3}] &&
        a.world.rows==[0,0,0,0,0,1,0,1] && b.error==None && b.completed==[budget.Span{start:5,end:8}] &&
        b.world.rows==[0,0,0,0,0,0,0,0] && length(box.upload(b.world,fn(run)=>Some("unexpected")).completed)==0;
}
fn blasts(reply:box.Update)->Bool {
    let bolt=state.Blast{p:center(),radius:0.3499999940395355f64,power:1.100000023841858f64,push:false};
    let nova=state.Blast{p:center(),radius:0.3199999928474426f64,power:0.41999998688697815f64,push:true};
    let order=box.deliver<List<u32>>(reply,[],fn(ids,id,e)=>ids.concat([id+choose(e.push,10,0)]));
    return reply.events==[bolt,nova] && order==[5,7,5,15,17,15];
}
fn visible(w:box.World)->Bool {
    let d=w.scene.data;
    let f=box.pick(w,eye(),r.identity().z);
    return w.rows==[1,1] && d.at_or(35,1.0)==0.0 && d.at_or(51,1.0)==0.0 &&
        w.scene.base.at_or(35,1.0)==0.0 && d.at_or(8193,0.0)==0.125 && d.at_or(8195,0.0)==3.0 &&
        d.at_or(8196,0.0)==0.018906250596046448 && d.at_or(8199,0.0)==5658714.0 &&
        d.at_or(8215,0.0)==7896190.0 && f==Some(grid.Target{..original(),index:513,part:0}) &&
        w.system.fold(fn(s)=>s.stats.fold(fn(k)=>k.flying==3 && k.steps==0,fn(u)=>false),fn(u)=>false);
}
fn returned(w:box.World)->Bool {
    let upload=box.upload(w,fn(run)=>None);
    let back=box.dispose(upload.world);
    return upload.completed==[budget.Span{start:0,end:2}] && back.scene.data.at_or(3,0.0)==0.5 &&
        back.scene.data.at_or(35,0.0)==3.0 && back.scene.base.at_or(51,0.0)==3.0 &&
        back.rows==[1,0] && back.scene.data.take(64)==scene().data.take(64) &&
        back.system.fold(fn(s)=>s.listeners==[5,7,5] && !s.busy && !s.started,fn(u)=>false);
}
fn exercise(w:box.World)->Bool {
    let listening=box.onBlast(box.onBlast(box.onBlast(w,5),7),5);
    let tap=box.pokeRay(listening,eye(),r.identity().z);
    let pushed=box.cast(tap.world,"nova",center(),tools.Options{..tools.defaults(),r:0.32f64,power:0.42f64});
    let reply=box.update(box.cast(pushed,"dig",center(),tools.defaults()),10f64);
    return w.count==1024 && w.scene.data.at_or(65,0.0)== -100.0 && w.scene.data.at_or(67,1.0)==0.0 &&
        w.scene.data.at_or(79,0.0)==46.0 && tap.hit==Some(original()) && blasts(reply) &&
        visible(reply.world) && returned(reply.world);
}
fn test_poke_breaks_wood_selects_flying_fragment_and_restores_on_dispose()->Bool {
    return spec().fold(fn(q)=>attach(q,false).fold(fn(w)=>exercise(w),fn(e)=>false),fn(e)=>false);
}

// The live KIT.sandbox.serve port receives init, run(0), cast('nova')
// while the reply is in flight, then a second run(0). Nothing moves
// between runs and there are no new particle rows in the second packet.
fn nova()->box.Cast {return box.Cast{spell:"nova",p:center(),o:tools.defaults()};}
fn packet(ticket:u32)->box.Packet {
    let hit=state.Blast{p:center(),radius:1.5f64,power:1.600000023841858f64,push:true};
    let stats=engine.Stats{steps:0,awake:1,chunks:1,flying:0};
    return box.Packet{ticket:ticket,rows:[],data:[],unc:[62,61,63,57,67,37,87],blasts:[hit],stats:stats};
}
fn afterCast(worker:box.Worker)->Bool {
    let run=box.Request{ticket:2,start:None,slots:512,commands:[],time:Some(0f64)};
    return worker.reply==None && box.serve(Some(worker.state),run).fold(
        fn(done)=>done.reply==Some(packet(2)),fn(u)=>false);
}
fn runWhilePending(worker:box.Worker)->Bool {
    let send=box.Request{ticket:1,start:None,slots:512,commands:[nova()],time:None};
    return worker.reply.fold(fn(p)=>p.rows==[0] && length(p.data)==8192 && length(p.blasts)==0,fn(u)=>false) &&
        box.serve(Some(worker.state),send).fold(fn(cast)=>afterCast(cast),fn(u)=>false);
}
fn workerRun(q:g.Spec)->Bool {
    let send=box.Request{ticket:1,start:Some(q),slots:512,commands:[],time:Some(0f64)};
    return box.serve(None,send).fold(fn(w)=>runWhilePending(w),fn(u)=>false);
}
fn test_busy_port_can_send_blast_and_exposed_cell_ids_without_a_particle_upload()->Bool {
    return spec().fold(fn(q)=>workerRun(q),fn(e)=>false);
}
fn report(w:box.World)->Bool {
    let second=box.update(box.clearRows(w),11f64);
    let p=packet(second.world.ticket);
    let answer=box.receive(second.world,p);
    let stale=box.receive(answer.world,p);
    let ids=box.deliver<List<u32>>(answer,[],fn(out,id,e)=>out.concat([id]));
    return second.post.fold(fn(q)=>q.time==Some(0f64) && q.start==None && length(q.commands)==0,fn(u)=>false) &&
        answer.events==p.blasts && ids==[17] && answer.world.rows==[1,0] && answer.world.scene.data.at_or(35,1.0)==0.0 &&
        answer.world.scene.base.at_or(35,1.0)==0.0 && length(stale.events)==0 &&
        box.deliver<u32>(stale,0,fn(n,id,e)=>n+1)==0;
}
fn busy(w:box.World)->Bool {
    let a=box.update(box.onBlast(w,17),11f64);
    let tap=box.pokeRay(box.World{..a.world,tool:"nova"},eye(),r.identity().z);
    let sent=box.update(tap.world,11f64);
    let blank=box.Packet{..packet(sent.world.ticket),rows:[0],data:w.scene.data.drop(8192),unc:[],blasts:[]};
    let initial=box.receive(sent.world,blank);
    return tap.hit==Some(original()) && length(sent.events)==0 && sent.world.rows==[0,0] &&
        sent.post.fold(fn(q)=>q.time==None && q.commands==[nova()],fn(u)=>false) &&
        initial.world.rows==[0,1] && length(initial.events)==0 && initial.world.scene.data.at_or(35,0.0)==3.0 &&
        report(initial.world);
}
fn test_busy_stage_defers_blast_callback_and_hides_baked_splat_only_on_worker_ack()->Bool {
    return spec().fold(fn(q)=>attach(q,true).fold(fn(w)=>busy(w),fn(e)=>false),fn(e)=>false);
}
