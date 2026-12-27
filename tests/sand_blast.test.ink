module Studio.SandBlastTests;
import "../src/sand_blast.ink" as blast;
import "../src/sand_grid.ink" as g;
import "../src/sand_state.ink" as st;
import "../src/rig.ink" as r;

// kq-sandbox.js at ee23e527e767bd90a47edc8a817c6774dbfd7a83. Probed the
// closure's blastAt, P arrays and xorshift state after each operation.
fn setup(seed:f64,loaded:Bool)->Result<g.Spec,String> {
    let base=g.grid(r.point(2f64,-3f64,1f64),r.point(1.25f64,1.25f64,1.25f64),0.25f64,None)?;
    let names=["air","wall","sand","stone","glass","water","fire","steam","gravel","dust","shards"];
    let shots=buffer(base.material).set(169,3).set(170,4).set(171,2).set(172,5)
        .set(173,3).set(178,3).set(122,3).set(220,2);
    let material=if loaded {shots.freeze()} else {base.material};
    return g.spec(g.Grid{..base,names:names,seed:seed,material:material},None,[],[]);
}
fn centre()->r.Point {return r.point(3.5f64,3.5f64,3.5f64);}
fn empty()->g.Particle {return g.Particle{p:r.zero(),v:r.zero(),material:0,temp:0f64};}
fn push(spec:g.Spec)->Bool {
    let q=blast.blastAt(st.create(spec),centre(),2.25f64,1.4f64,0f64,false,true);
    let event=st.Blast{p:r.point(2.625f64,-2.375f64,1.625f64),radius:0.5625f64,power:1.4f64,push:true};
    let first=q.flying.at_or(0,empty());
    return q.rng==2804875078 && q.flyDirty && q.ages==[0,0,0,0] && q.events.freeze()==[event] &&
        q.flying.map(fn(p)=>p.material)==[10,2,5,2] && q.material.at_or(169,0)==3 && q.material.at_or(170,1)==0 &&
        first.v==r.point(-0.6536626815795898f64,0.1944444477558136f64,0f64) &&
        q.flying.at_or(1,empty()).v.y==0.3484444320201874f64 &&
        q.flying.at_or(3,empty()).v.y==1.5786504745483398f64 && q.awake.at_or(0,0)==8;
}
fn test_only_brittle_solids_break_on_push()->Bool {
    return setup(1f64,true).fold(fn(spec)=>push(spec),fn(e)=>false);
}
fn hot(spec:g.Spec)->Bool {
    let q=blast.blastAt(st.create(spec),centre(),2.25f64,1.4f64,600f64,true,false);
    let materials=q.material.freeze();
    return q.rng==909582762 && length(materials.filter(fn(k)=>k==6))==9 &&
        materials.at_or(171,1)==0 && q.temp.at_or(171,0f64)==617.3333129882812f64 &&
        q.flying.map(fn(p)=>p.material)==[10,5,2] && q.flying.at_or(1,empty()).temp==353.3333435058594f64 &&
        q.flying.at_or(1,empty()).v.x==1.1591050624847412f64;
}
fn test_fire_heat_and_vaporisation_draw_order()->Bool {
    return setup(1f64,true).fold(fn(spec)=>hot(spec),fn(e)=>false);
}
fn dust(spec:g.Spec)->Bool {
    let q=blast.blastAt(st.create(spec),centre(),2.25f64,1.4f64,0f64,false,false);
    return q.rng==4050656534 && q.material.at_or(178,0)==9 && q.life.at_or(178,0)==80;
}
fn test_stone_crumbling_rerolls_lifetime()->Bool {
    return setup(4f64,true).fold(fn(spec)=>dust(spec),fn(e)=>false);
}
fn floorShot(s:st.Live,m:u32,temp:f64)->st.Live {
    return blast.fling(s,r.point(2.5f64,1.1f64,2.5f64),r.point(0f64,-1f64,0f64),m,temp);
}
fn stacked(spec:g.Spec)->Bool {
    let pair=floorShot(floorShot(st.create(spec),2,23f64),7,108f64);
    let q=blast.stepFlying(pair);
    return q.rng==1140519026 && length(q.flying)==0 && length(q.ages)==0 && q.flyDirty &&
        q.material.at_or(65,0)==2 && q.temp.at_or(65,0f64)==23f64 && q.tone.at_or(65,0)==118 &&
        q.material.at_or(114,0)==7 && q.tone.at_or(114,0)==67 && q.life.at_or(114,0)==500;
}
fn test_land_above_last_deposit_without_lifetime_draw()->Bool {
    return setup(1f64,false).fold(fn(spec)=>stacked(spec),fn(e)=>false);
}
fn swapLast(spec:g.Spec)->Bool {
    let a=floorShot(st.create(spec),7,108f64);
    let b=blast.fling(a,r.point(1.2f64,4.2f64,1.7f64),r.point(1.6f64,0.3f64,-0.2f64),2,20f64);
    let c=floorShot(b,2,72f64);
    let q=blast.stepFlying(blast.fling(c,r.point(3.5f64,4.5f64,2.5f64),r.zero(),5,11f64));
    let v=q.flying.at_or(1,empty());
    return q.rng==1140519026 && q.material.at_or(65,0)==2 && q.temp.at_or(65,0f64)==72f64 &&
        q.flying.map(fn(p)=>p.material)==[5,2] && q.ages==[1,1] &&
        v.p==r.point(2.7760000228881836f64,4.449999809265137f64,1.503000020980835f64) &&
        v.v==r.point(1.5759999752044678f64,0.25f64,-0.19699999690055847f64);
}
fn test_swap_last_and_float32_at_every_substep()->Bool {
    return setup(1f64,false).fold(fn(spec)=>swapLast(spec),fn(e)=>false);
}
fn impact(spec:g.Spec)->Bool {
    let s=st.create(spec);
    let obstacle=st.Live{..s,material:s.material.set(67,3)};
    let p=blast.fling(obstacle,r.point(1.1f64,1.5f64,2.5f64),r.point(4.2f64,0f64,0f64),2,29.1f64);
    let q=blast.stepFlying(p);
    return q.rng==1987956748 && length(q.flying)==0 && q.material.at_or(65,1)==0 && q.material.at_or(66,0)==2 &&
        q.material.at_or(67,0)==3 && q.tone.at_or(66,0)==118 && q.temp.at_or(66,0f64)==29.100000381469727f64;
}
fn test_substep_lands_in_last_open_cell()->Bool {
    return setup(1f64,false).fold(fn(spec)=>impact(spec),fn(e)=>false);
}
fn expiry(spec:g.Spec)->Bool {
    let s=blast.fling(st.create(spec),centre(),r.zero(),2,502.141f64);
    let last=blast.stepFlying(st.Live{..s,ages:[239],flyDirty:false});
    let survived=last.rng==966016684 && last.ages==[240] && last.flyDirty &&
        last.flying.at_or(0,empty()).p.y==3.450000047683716f64;
    let q=blast.stepFlying(st.Live{..last,flyDirty:false});
    return survived && q.rng==1987956748 && q.flyDirty && length(q.flying)==0 &&
        q.material.at_or(171,0)==2 && q.temp.at_or(171,0f64)==502.1409912109375f64 && q.tone.at_or(171,0)==118;
}
fn test_age_240_still_flies()->Bool {
    return setup(1f64,false).fold(fn(spec)=>expiry(spec),fn(e)=>false);
}
fn full(spec:g.Spec)->Bool {
    let s=st.create(spec);
    let zero:u32=0;
    let pool=st.Live{..s,material:s.material.set(171,2),flying:buffer_fill(6000,empty()).freeze(),
        ages:buffer_fill(6000,zero).freeze()};
    let refused=blast.fling(pool,centre(),r.zero(),7,108f64);
    let q=blast.blastAt(refused,centre(),0.5f64,1f64,12f64,false,false);
    return length(q.flying)==6000 && length(q.ages)==6000 && !q.flyDirty && q.rng==1987956748 &&
        q.material.at_or(171,0)==2 && q.temp.at_or(171,0f64)==31.760000228881836f64;
}
fn test_full_pool_consumes_speed_without_vacating()->Bool {
    return setup(1f64,false).fold(fn(spec)=>full(spec),fn(e)=>false);
}
fn wall(spec:g.Spec)->Bool {
    let s=st.create(spec);
    let block=st.Live{..s,material:s.material.set(171,1)};
    let q=blast.blastAt(block,centre(),0.5f64,1f64,12f64,true,false);
    return q.rng==966016684 && q.material.at_or(171,0)==1 && q.temp.at_or(171,0f64)==31.760000228881836f64;
}
fn test_heat_precedes_wall_check()->Bool {
    return setup(1f64,false).fold(fn(spec)=>wall(spec),fn(e)=>false);
}
