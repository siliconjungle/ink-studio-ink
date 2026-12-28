module Studio.ParticleStageTests;
import "../src/particle_stage.ink" as ps;
import "../src/particle_impacts.ink" as impact;
import "../src/rig.ink" as r;
import "../src/splat_builder.ink" as b;
import "../src/splats_frames.ink" as frames;
import "../src/render_splat_upload.ink" as upload;

fn palette()->List<u32> {return [0x223344,0xfedcba,0x123456,0x020407];}
fn sample()->Result<ps.Stage,String> {
    let scene=b.makeBuilder(42,palette());
    let paint=b.swatch(scene.settings,1,1f64);
    return ps.create(b.iso(scene,r.zero(),0.4f64,paint),2);
}
fn test_reserved_pool()->Bool {
    return sample().fold(fn(s)=>s.pool==ps.Pool{first:1,n:2} && s.scene.data==s.scene.base &&
        s.scene.data.drop(16).take(12)==[0.0,-99.0,0.0,0.0,0.0025,0.0,0.0,4469538.0,0.0025,0.0,0.0025,16.0],fn(e)=>false);
}

// ee23e527 k1-stage + k7-particles, with kc-data's emitter registered
// before the pool, one static splat and two reserved splats.
fn weather(on:Bool)->ps.Rain {
    return ps.Rain{lo:r.point(-2f64,0f64,-1f64),hi:r.point(1f64,3f64,4f64),rate:25f64,ramp:[1,2,3],visible:on};
}
fn uploadable(rows:List<upload.Transfer>)->Bool {
    return length(rows)==1 && length(rows.filter(fn(q)=>q.read==48 && q.zeros==8144 && q.rect.offset==0))==1;
}
fn firstDrop(s:ps.Stage)->Bool {
    let idle=ps.rainfall(s,weather(true),0.02f64,10f64);
    let a=ps.rainfall(idle,weather(true),0.02f64,10.02f64);
    let packed:List<f32>=[-1.0427743196487427,2.655021905899048,3.6123406887054443,3.0,
        0.00047141878167167306,-0.0030797382351011038,0.0,459778.0,0.13320524990558624,0.0,0.0004,16.0];
    let frame=frames.sample(a.scene,a.time,1);
    var matchData:Bool=true;
    var lane:u32=16;
    for expected in packed {
        matchData=matchData && a.scene.data.at_or(lane,-1.0)==expected;
        lane=lane+1;
    }
    return matchData && idle.carry==0.5f64 && idle.rows==[0] && idle.time==0f64 && a.live==1 && a.rows==[1] &&
        a.scene.data.take(16)==s.scene.data.take(16) && a.scene.base.at_or(17,0.0)==-99.0 &&
        a.scene.base.at_or(19,0.0)==3.0 && a.scene.base.at_or(23,0.0)==459778.0 &&
        frame.position.y==2.655021905899048f64 && frame.opacity==3f64 &&
        ps.transfers(a,0).fold(fn(rows)=>uploadable(rows),fn(e)=>false);
}
fn test_renderable_first_drop()->Bool {return sample().fold(fn(s)=>firstDrop(s),fn(e)=>false);}
fn drain(s:ps.Stage)->Bool {
    let off=weather(false);
    let a=ps.rainfall(ps.clearRows(s),off,0.05f64,10.21f64);
    let b1=ps.rainfall(ps.clearRows(a),off,0.05f64,10.26f64);
    let c=ps.rainfall(ps.clearRows(b1),off,0.05f64,10.31f64);
    let d=ps.rainfall(ps.clearRows(c),off,0.05f64,10.36f64);
    return a.live==2 && b1.live==2 && c.live==1 && ps.sleeping(d) && d.rows==[0] &&
        b1.scene.data.at_or(17,0.0)==-99.0 && b1.scene.data.at_or(35,0.0)==3.0 &&
        c.scene.data.at_or(33,0.0)==-99.0 && c.scene.base.at_or(35,1.0)==0.0 && c.rows==[1] &&
        d.carry==s.carry && d.seed==s.seed && ps.transfers(d,0).fold(fn(rows)=>length(rows)==0,fn(e)=>false);
}
fn rotate(s:ps.Stage)->Bool {
    let on=weather(true);
    let a=ps.rainfall(ps.rainfall(s,on,0.02f64,10f64),on,0.02f64,10.02f64);
    let full=ps.rainfall(a,on,0.08f64,10.04f64);
    let overwrite=ps.rainfall(full,on,0.04f64,10.12f64);
    return full.carry==0.25f64 && full.cursor==0 && full.live==2 &&
        full.scene.data.at_or(17,0.0)==1.7925769090652466 && full.scene.data.at_or(33,0.0)==2.1209259033203125 &&
        overwrite.scene.data.at_or(16,0.0)==-0.5820255279541016 &&
        drain(ps.rainfall(overwrite,on,0.05f64,10.16f64));
}
fn test_clamp_wrap_and_sleep()->Bool {return sample().fold(fn(s)=>rotate(s),fn(e)=>false);}

// k7-particles direct emission. Flow samples the previous position and
// local stage clock. A fixed flash skips both motion and floor handling.
fn loose(s:ps.Stage,time:f64)->ps.Stage {
    return ps.update(s,0.05f64,time,fn(p,t)=>r.point(p.x,t,-2f64),fn(x,z)=>0f64);
}
fn pair(s:ps.Stage)->ps.Stage {
    let smoke=ps.Emission{..ps.particle(r.point(0.4f64,0.84f64,0.35f64)),v:r.point(0f64,0.43f64,0f64),
        ride:0.9f64,drag:0.8f64,life:1.95f64,size:0.115f64,fade:1f64,cols:[3,2,1]};
    let flash=ps.Emission{..ps.particle(r.point(1f64,2f64,3f64)),v:r.point(1f64,2f64,3f64),
        life:0.06f64,size:0.26f64,fixed:true,fade:0f64};
    return ps.emitMany(s,[smoke,flash]);
}
fn current(s:ps.Stage)->Bool {
    let pending=pair(s);
    let a=loose(pending,10f64);
    let next=loose(ps.clearRows(a),10.05f64);
    return !ps.sleeping(pending) && pending.live==0 && pending.scene.data==s.scene.data && a.live==2 &&
        a.scene.data.drop(16).take(5)==[0.4051840007305145,0.8550671935081482,0.3240799903869629,3.0,0.012555490247905254] &&
        a.scene.data.drop(32).take(8)==[1.0,2.0,3.0,3.0,0.06759999692440033,0.0,0.0,12246270.0] &&
        next.scene.data.drop(16).take(3)==[0.4140681326389313,0.8662742972373962,0.27999526262283325] &&
        next.live==1 && next.scene.data.drop(32).take(4)==[1.0,-99.0,3.0,0.0];
}
fn test_flow_and_fixed_expiry()->Bool {return sample().fold(fn(s)=>current(s),fn(e)=>false);}
fn release(s:ps.Stage)->Bool {
    let a=loose(pair(s),10f64);
    let grabbed=ps.clearRows(ps.Stage{..a,physicsOwned:[false,false,true]});
    let moved=loose(grabbed,10.05f64);
    let detached=ps.dispose(ps.clearRows(moved));
    let idle=ps.rainfall(ps.clearRows(detached),weather(true),0.05f64,11f64);
    return moved.scene.data.drop(32)==a.scene.data.drop(32) && detached.scene.data.drop(32)==a.scene.data.drop(32) &&
        detached.rows==[1] && detached.scene.data.at_or(17,0.0)==-99.0 && detached.scene.base.at_or(19,1.0)==0.0 &&
        detached.scene.data.take(16)==s.scene.data.take(16) && ps.sleeping(detached) &&
        idle.rows==[0] && idle.time==detached.time && idle.carry==0f64 && length(pair(idle).slots)==0;
}
fn test_dispose_preserves_physics_ownership()->Bool {return sample().fold(fn(s)=>release(s),fn(e)=>false);}

// The original marks i >> 9. A physics claim on slot 511 leaves
// exactly one partial texture row to upload, starting at float 8192.
fn boundary(s:ps.Stage)->Bool {
    let box=weather(true);
    let owned=buffer_fill(512,false).set(511,true).freeze();
    let a=ps.rain(ps.Stage{..s,physicsOwned:owned},box.lo,box.hi,2,[3,2,1]);
    let moved=loose(a,1f64);
    return moved.live==2 && moved.rows==[0,1] &&
        moved.scene.data.drop(8192).take(3)==[0.6792914867401123,2.11985445022583,1.263554573059082] &&
        ps.transfers(moved,0).fold(fn(rows)=>length(rows)==1 &&
            length(rows.filter(fn(q)=>q.rect.offset==8192 && q.read==16 && q.zeros==8176))==1,fn(e)=>false);
}
fn test_claim_across_texture_boundary()->Bool {
    let words:Buffer<f32>=buffer_fill(513*16,0.0);
    let world=frames.world(words.freeze());
    return ps.attach(world,ps.Pool{first:511,n:2},palette()).fold(fn(s)=>boundary(s),fn(e)=>false);
}

// secondary-emission.test.js calls the system directly with dt > life.
fn materialReceivers()->Result<ps.ImpactStream,String> {
    let a=impact.Receiver{id:"basin",material:"water",y:0f64,left:-2f64,right:0f64,back:-1f64,front:1f64};
    let paving=impact.Receiver{..a,id:"paving",material:"stone",left:0f64,right:2f64};
    let surfaces=impact.receivers([a,paving])?;
    return Ok(ps.ImpactStream{surfaces:surfaces,source:Some("live"),
        ids:["particle-0-0","particle-0-1","","particle-0-3","particle-0-4"]});
}
fn liveDrops()->Result<Bool,String> {
    let s=ps.create(b.makeBuilder(11,[0x222d35,0xffdb73]),5)?;
    let stream=materialReceivers()?;
    let water=ps.Emission{..ps.particle(r.point(-1f64,0.36f64,0f64)),v:r.point(0f64,-3f64,0f64),size:0.06f64,life:0.15f64};
    let stone=ps.Emission{..water,p:r.point(1f64,0.36f64,0f64)};
    let fixed=ps.Emission{..water,fixed:true,v:r.zero(),life:1f64};
    // A fifth drop reaches the surface exactly at expiry.
    let edge=ps.Emission{..water,size:0.125f64,p:r.point(-1f64,0.5f64,0f64),life:0.125f64};
    let batch=ps.emitMany(s,[water,stone,water,fixed,edge]);
    return observeHits(batch,stream);
}
fn hitFrame(s:ps.Stage,t:f64,stream:ps.ImpactStream)->Result<ps.ImpactFrame,String> {
    return ps.updateImpacts(s,0.2f64,t,stream,fn(pt)=>fn(time)=>r.zero(),fn(x)=>fn(z)=>0f64);
}
fn observeHits(batch:ps.Stage,stream:ps.ImpactStream)->Result<Bool,String> {
    let a=hitFrame(batch,0.2f64,stream)?;
    let again=hitFrame(a.stage,0.4f64,stream)?;
    return Ok(checkContacts(a,again));
}
fn checkContacts(a:ps.ImpactFrame,again:ps.ImpactFrame)->Bool {
    return a.contacts.map(fn(h)=>h.material)==["water","stone"] &&
        a.contacts.map(fn(h)=>h.particle)==["live/particle-0-0","live/particle-0-1"] &&
        length(a.contacts.filter(fn(h)=>h.time>0.099999999f64&&h.time<0.100000001f64&&h.point.y==0f64&&h.speed==3f64))==2 &&
        a.stage.live==1&&again.stage.live==1&&length(again.contacts)==0;
}
fn test_last_step_material_hits_consume_once_and_skip_expiry()->Bool {return liveDrops()==Ok(true);}

fn flagged(i:u32,p:b.Paint)->b.Paint {return b.Paint{..p,flags:choose(i==0,48,0),phase:f64_from_u32(i)};}
fn reservation()->Result<ps.Stage,String> {
    let b0=b.makeBuilder(73,palette());
    let q=ps.poolWith(b0,2,fn(i)=>fn(p)=>flagged(i,p));
    let world=b.finish(q.next);
    return ps.attach(frames.world(world.data),q.pool,world.palette);
}
fn manual(s:ps.Stage)->Bool {
    let one=ps.take(ps.allocator(s.pool));
    let two=ps.take(one.next);
    let fresh=ps.take(two.next);
    let q=ps.poolPut(s,one.index,r.point(3f64,2f64,1f64),0.25f64,73.0,0.5f64,Some(r.point(0f64,2f64,0f64)),0.5f64);
    let hidden=ps.poolHide(q,one.index);
    let locked=ps.Stage{..q,physicsOwned:[true]};
    return [one.index,two.index,fresh.index]==[0,1,0]&&one.next.live==[0.0,0.0]&&
        q.scene.data.take(12)==[3.0,2.0,1.0,0.5,0.0625,0.0,0.0,73.0,0.8125,0.0,0.0625,48.0]&&
        q.scene.data.drop(27).take(2)==[0.0,1.0]&&q.scene.base.at_or(7,0.0)==73.0&&
        hidden.scene.data.at_or(1,0.0)== -99.0&&hidden.scene.base.at_or(3,1.0)==0.0&&
        ps.poolHide(locked,0)==locked&&ps.poolPut(locked,0,r.zero(),1f64,1.0,1f64,None,0f64)==locked;
}
fn test_flags_take_write_hide_and_physics_ownership()->Bool {
    return reservation().fold(fn(s)=>manual(s),fn(e)=>false);
}
