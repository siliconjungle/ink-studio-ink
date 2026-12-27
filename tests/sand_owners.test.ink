module Studio.SandOwnersTests;
import "../src/sand_owners.ink" as own;
import "../src/sand_grid.ink" as g;
import "../src/rig.ink" as r;

fn test_block_sizes()->Bool {
    let n=g.Size{x:6,y:5,z:7};
    return own.layout(514,n,513)==own.Layout{start:1024,slots:1024,row0:2,count:2048} &&
        own.layout(512,n,0).slots==24064 && own.layout(0,n,500000).slots==400384 &&
        own.layout(0,g.Size{x:100,y:50,z:100},0).slots==48128;
}

fn test_initialize_preserves_spare_lanes()->Bool {
    let n=g.Size{x:6,y:5,z:7};
    let data=buffer_fill(512*16+4,0.5);
    let ready=own.initialize(data,512,own.layout(512,n,1));
    return ready.len()==16384 && ready.at_or(8191,0.0)==0.5 &&
        ready.at_or(8192,0.0)==0.5 && ready.at_or(8193,0.0)== -100.0 &&
        ready.at_or(8194,0.0)==0.5 && ready.at_or(8195,1.0)==0.0 &&
        ready.at_or(16369,0.0)== -100.0 && ready.at_or(16383,1.0)==0.0;
}

// kq-sandbox.js ee23e527, worker callbacks unc=[160,49,49,156,333]
// then [49,50,55,91]. Index 1 ties four baked cells. Indices 3 and
// 4 bracket the 1.3-cell threshold. Index 5 lies outside the shell.
fn field()->Result<g.Grid,String> {
    return g.grid(r.point(-1f64,0.5f64,-2f64),r.point(2f64,1.5f64,2.5f64),0.5f64,None);
}
fn bake(room:g.Grid)->g.Grid {
    var bk:Buffer<u32>=buffer(room.baked);
    let ids:List<u32>=[49,50,55,91,156,160];
    for i in ids {bk=bk.set(i,1);}
    return g.Grid{..room,baked:bk.freeze()};
}
fn put(d:Buffer<f32>,i:u32,x:f32,y:f32,z:f32,a:f32)->Buffer<f32> {
    let k=16*i;
    return d.set(k,x).set(k+1,y).set(k+2,z).set(k+3,a).set(k+15,42.0);
}
fn stage()->List<f32> {
    var d:Buffer<f32>=buffer_fill(515*16,0.0);
    d=put(d,0,-0.75,0.75,-1.75,0.25);
    d=put(d,1,-0.5,1.0,-1.5,0.375);
    d=put(d,2,-0.25,0.75,-1.75,0.5);
    d=put(d,3,-1.40001,0.75,-1.75,1.0);
    d=put(d,4,-1.39999,0.75,-1.75,0.75);
    d=put(d,5,-1.51,1.75,0.25,0.5);
    d=put(d,6,-0.75,1.25,-1.75,0.875);
    d=put(d,7,-0.75,0.75,-1.25,1.0);
    d=put(d,512,-0.75,0.75,-1.75,-0.125);
    d=put(d,513,0.75,1.75,0.25,0.625);
    d=put(d,514,-0.75,0.75,-1.75,0.75);
    return d.freeze();
}
fn restore(room:g.Grid,d:List<f32>,first:own.Delta)->Bool {
    let live=own.apply(buffer(d),first.writes).freeze();
    let next=own.handOver(first.state,room,live,514,[49,50,55,91]);
    if next.rows!=[0] || next.writes.map(fn(w)=>w.index)!=[2,7,6] {return false;}
    let hidden=own.apply(buffer(live),next.writes).freeze();
    let done=own.dispose(next.state);
    let after=own.apply(buffer(hidden),done.writes).freeze();
    return done.rows==[1,0] && done.writes.map(fn(w)=>w.index)==[513,0,1,4,512,2,7,6] &&
        after==d && own.dispose(done.state).writes==[];
}
fn sequence(room:g.Grid,d:List<f32>)->Bool {
    let idle=own.handOver(own.create(),room,d,514,[]);
    if length(idle.state.ownAt)!=0 {return false;}
    let first=own.handOver(idle.state,room,d,514,[160,49,49,156,333]);
    if first.state.ownList!=[0,1,4,512,2,7,6,513] || first.rows!=[1,0] {return false;}
    if first.writes.map(fn(w)=>w.index)!=[513,0,1,4,512] {return false;}
    return restore(room,d,first);
}
fn test_worker_handover_and_dispose()->Bool {
    return field().fold(fn(q)=>sequence(bake(q),stage()),fn(e)=>false);
}

// sys.dispose clears hidden but keeps the original ownership map. The
// animation can then move a splat and give it a different live opacity.
fn restart(room:g.Grid)->Bool {
    let d=put(buffer_fill(16,0.0),0,-0.75,0.75,-1.75,0.25).freeze();
    let a=own.handOver(own.create(),room,d,1,[49]);
    let back=own.dispose(a.state);
    if back.writes!=[own.Opacity{index:0,alpha:0.25}] {return false;}
    let moved=buffer(d).set(0,-0.25).set(3,0.875).freeze();
    let b=own.handOver(back.state,room,moved,1,[49]);
    return b.writes==[own.Opacity{index:0,alpha:0.0}] &&
        own.dispose(b.state).writes==[own.Opacity{index:0,alpha:0.875}];
}
fn test_resume_after_disposal()->Bool {
    return field().fold(fn(q)=>restart(bake(q)),fn(e)=>false);
}
