module Studio.SandboxTests;

import "../src/sandbox.ink" as box;
import "../src/sand_grid.ink" as g;
import "../src/sand_tools.ink" as tools;
import "../src/splats_frames.ink" as frames;
import "../src/rig.ink" as r;

// ee23e527 kq-sandbox.js. One original splat belongs to a baked
// wooden cell. Its unused last word is a sentinel for row alignment.
fn middle()->r.Point {return r.point(0.375f64,0.375f64,0.375f64);}
fn distance(p:r.Point)->f64 {
    let d=r.sub(p,middle());
    return sqrt(r.dot(d,d))-0.19f64;
}
fn timber()->Result<g.Grid,String> {
    let a=g.grid(r.point(0f64,0f64,0f64),r.point(0.75f64,0.75f64,0.75f64),0.25f64,None)?;
    return g.walls(a,fn(p)=>distance(p),None,fn(p)=>"wood");
}
fn field()->Result<g.Spec,String> {
    let b=timber()?;
    return g.spec(g.Grid{..b,tool:"dig",seed:379f64},Some([11189196,4495701]),[],[]);
}
fn scene()->frames.World {
    return frames.world([0.375,0.375,0.375,0.625,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,42.0]);
}
fn create(worker:Bool)->Result<box.World,String> {
    let spec=field()?;
    return box.attach(box.world(scene(),Some(spec)),box.Options{slots:512,budget:3,worker:worker});
}
fn refused(q:g.Spec)->Bool {
    let w=box.world(scene(),Some(q));
    return box.attach(box.World{..w,moving:true},box.options(true)).fold(fn(v)=>false,
        fn(e)=>e=="sandbox: attach before anything else sets the world moving");
}
fn test_absent_and_already_moving_worlds()->Bool {
    let w=box.world(scene(),None);
    let next=box.World{..w,moving:true};
    return box.attach(next,box.options(false)).fold(fn(v)=>v==next,fn(e)=>false) &&
        field().fold(fn(q)=>refused(q),fn(e)=>false) && box.options(true).budget==3;
}
fn opacity(w:box.World,value:f32)->Bool {
    let q=w.scene;
    return w.count==1024 && length(q.data)==16384 && length(q.base)==16384 &&
        q.data.at_or(3,2.0)==value && q.base.at_or(3,2.0)==value &&
        q.data.at_or(15,0.0)==42.0 && q.data.at_or(8193,0.0)== -100.0 && q.data.at_or(8195,1.0)==0.0;
}
fn steps(w:box.World)->u32 {
    return w.system.fold(fn(s)=>s.stats.fold(fn(stats)=>stats.steps,fn(unit)=>99),fn(unit)=>98);
}
fn local(w:box.World)->Bool {
    let a=box.update(w,10.25f64).world;
    let b=box.update(box.poke(box.clearRows(a),Some(middle())),11.25f64).world;
    let c=box.dispose(box.clearRows(b));
    let d=box.update(c,99f64).world;
    return opacity(w,0.625) && w.rows==[0,0] && w.tool=="dig" &&
        opacity(a,0.625) && a.rows==[0,1] && steps(a)==0 &&
        opacity(b,0.0) && b.rows==[1,0] && steps(b)==3 &&
        opacity(c,0.625) && c.rows==[1,0] && steps(c)==99 &&
        opacity(d,0.625) && d.rows==[1,1] && steps(d)==0;
}
// Three complete frame uploads. Run with the trace budget in scripts/check.sh.
fn local_budget_baked_handover_and_clock_reset()->Bool {
    return create(false).fold(fn(w)=>local(w),fn(e)=>false);
}
fn busy(w:box.World,msg:box.Request)->Bool {
    let a=box.update(w,13f64);
    let b=box.update(box.poke(w,Some(middle())),14f64);
    return msg.time==Some(0f64) && msg.slots==512 && msg.start.fold(fn(q)=>q.field.tool=="dig",fn(unit)=>false) &&
        a.post.fold(fn(v)=>false,fn(unit)=>true) &&
        b.post.fold(fn(v)=>v.commands==[box.Cast{spell:"dig",p:middle(),o:tools.defaults()}] &&
            v.time.fold(fn(t)=>false,fn(unit)=>true) && v.start.fold(fn(q)=>false,fn(unit)=>true),fn(unit)=>false);
}
fn queued(w:box.World)->Bool {
    let a=box.update(w,12f64);
    return a.post.fold(fn(msg)=>busy(a.world,msg),fn(unit)=>false);
}
fn test_busy_frame_defers_time_but_delivers_tools()->Bool {
    return create(true).fold(fn(w)=>queued(w),fn(e)=>false);
}
fn returned(w:box.World,p:box.Packet)->Bool {
    let b=box.receive(w,p);
    let c=box.dispose(b.world);
    let fresh=box.update(box.clearRows(c),92f64);
    let stale=box.receive(fresh.world,p);
    return p.rows==[0] && length(p.data)==8192 && p.unc==[37,62,57,61,63,67,87] &&
        opacity(b.world,0.0) && b.world.rows==[1,1] && steps(b.world)==0 &&
        opacity(c,0.625) && stale.world.rows==[0,0] && opacity(stale.world,0.625) &&
        stale.world.ticket!=p.ticket && length(stale.events)==0;
}
// The worker protocol accepts init, cast and run in that order. Its
// first frame transfers a whole row plus the revealed baked owners.
fn deliver(w:box.World,q:box.Request)->Bool {
    let dig=box.Cast{spell:"dig",p:middle(),o:tools.defaults()};
    let batch=box.Request{..q,commands:[dig]};
    return box.serve(None,batch).fold(fn(worker)=>worker.reply.fold(fn(p)=>returned(w,p),fn(unit)=>false),
        fn(unit)=>false);
}
fn remote(w:box.World)->Bool {
    let a=box.update(w,22f64);
    return a.post.fold(fn(q)=>deliver(a.world,q),fn(unit)=>false);
}
fn before(w:box.World)->Bool {
    let local=box.cast(w,"dig",middle(),tools.defaults());
    let a=box.update(local,22f64);
    return local.system.fold(fn(s)=>s.sim!=None && length(s.queue)==0,fn(unit)=>false) &&
        a.post.fold(fn(q)=>q.start!=None && q.time==Some(0f64) && q.commands==[],fn(unit)=>false);
}
fn test_early_cast_stays_local_before_worker_init_and_after_dispose()->Bool {
    return create(true).fold(fn(w)=>before(w) && before(box.dispose(box.update(w,10f64).world)),fn(e)=>false);
}
fn test_worker_return_applies_both_rows_and_discards_late_answers()->Bool {
    return create(true).fold(fn(w)=>remote(w),fn(e)=>false);
}
