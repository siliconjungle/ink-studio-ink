module Studio.ParticleSystemTests;
import "../src/particle_system.ink" as live;
import "../src/particle_stage.ink" as ps;
import "../src/particle_impacts.ink" as impact;
import "../src/rig.ink" as r;
import "../src/splat_builder.ink" as b;

// stale-instance-transforms.test.js. Hold only the first generation's
// position and scale, then overwrite that slot without a pause.
fn moving(x:f64,y:f64)->ps.Emission {
    return ps.Emission{..ps.particle(r.point(x,y,0f64)),v:r.point(1f64,0f64,0f64),size:0.1f64};
}
fn hold(p:live.Pose)->live.Pose {
    if p.id.generation!=0 {return p;}
    return live.Pose{..p,position:r.zero(),scale:0.1f64};
}
fn draw(s:ps.Stage,time:f64)->Result<ps.Stage,String> {
    let q=ps.update(s,0.04f64,time,fn(p)=>fn(t)=>r.zero(),fn(x)=>fn(z)=> -1e9f64);
    return live.renderTransforms(q,fn(t)=>fn(rows)=>rows.map(fn(item)=>hold(item)));
}
fn recycle()->Result<Bool,String> {
    let s=ps.create(b.makeBuilder(1,[0,0xffffff]),2)?;
    let one=ps.Emission{..moving(0f64,0f64),streak:0.2f64,grow:2f64};
    let both=ps.emitMany(s,[one,moving(0f64,1f64)]);
    let start=ps.update(both,0f64,0f64,fn(p)=>fn(t)=>r.zero(),fn(x)=>fn(z)=> -1e9f64);
    let a=draw(start,0.04f64)?;
    let next=draw(ps.emit(a,moving(5f64,0f64)),0.08f64)?;
    return Ok(a.slots.map(fn(q)=>q.e.p.x)==[0.04f64,0.04f64]&&a.scene.data.at_or(0,1.0)==0.0&&
        a.scene.data.at_or(8,0.0)==0.01&&a.scene.data.at_or(16,0.0)==0.04&&next.scene.data.at_or(0,0.0)==5.04&&
        live.capture(next).map(fn(p)=>live.label(p.id))==["particle-0-2","particle-0-1"]);
}
fn test_display_hold_preserves_motion_and_recycling()->Bool {return recycle()==Ok(true);}
fn invalid()->Result<Bool,String> {
    let s=ps.create(b.makeBuilder(1,[0,0xffffff]),2)?;
    let a=ps.emitMany(s,[moving(0f64,0f64),moving(1f64,1f64)]);
    let bad=live.renderTransforms(a,fn(t)=>fn(rows)=>rows.take(1).concat(rows.take(1)));
    let swapped=live.renderTransforms(a,fn(t)=>fn(rows)=>rows.drop(1).concat(rows.take(1)))?;
    return Ok(bad.fold(fn(v)=>false,fn(e)=>true)&&swapped.scene.data.at_or(16,0.0)==1.0);
}
fn test_order_independent_poses_reject_duplicate_ids()->Bool {return invalid()==Ok(true);}
fn run(s:live.System,t:f64)->Result<live.System,String> {
    return live.advance(s,0.2f64,t,fn(p)=>fn(time)=>None,fn(x)=>fn(z)=> -1e9f64);
}
fn hits()->Result<Bool,String> {
    let s=ps.create(b.makeBuilder(11,[0,0xffdb73]),2)?;
    let a=impact.Receiver{id:"basin",material:"water",y:0f64,left:-2f64,right:0f64,back:-1f64,front:1f64};
    let drop=ps.Emission{..ps.particle(r.point(-1f64,0.36f64,0f64)),v:r.point(0f64,-3f64,0f64),size:0.06f64,life:0.15f64};
    let queue=ps.emitMany(s,[drop,ps.Emission{..drop,materialImpact:false},drop]);
    let system=live.bind(queue,[a],Some("live"))?;
    let first=run(system,0.2f64)?;
    let last=run(first,0.4f64)?;
    return Ok(first.contacts.map(fn(q)=>q.id)==["particle-impact/live/particle-0-2"]&&last.contacts==first.contacts&&
        last.stage.live==0&&length(live.clearContacts(last).contacts)==0);
}
fn test_material_receipts_follow_slot_owner_and_opt_out()->Bool {return hits()==Ok(true);}

// Match the receiving material track's tangent projection for a vertical
// drop. It falls back to V.perp(up) when the horizontal velocity is zero.
fn accept(prior:List<impact.Contact>,hit:impact.Contact)->List<impact.Contact> {
    let forward=r.point(0f64,0f64,1f64);
    let h=impact.Contact{..hit,heading:if hit.heading==r.zero() {forward} else {hit.heading}};
    return prior.concat([h]);
}
fn trackStep(s:live.System)->Result<live.System,String> {
    return live.advanceWith(s,0.2f64,0.2f64,fn(p,t)=>None,fn(x,z)=> -1e9f64,fn(old,h)=>accept(old,h));
}
fn tracked()->Result<Bool,String> {
    let s=ps.create(b.makeBuilder(11,[0,0xffdb73]),1)?;
    let a=impact.Receiver{id:"basin",material:"water",y:0f64,left:-2f64,right:0f64,back:-1f64,front:1f64};
    let drop=ps.Emission{..ps.particle(r.point(-1f64,0.36f64,0f64)),v:r.point(0f64,-3f64,0f64),size:0.06f64,life:0.15f64};
    let tagged=live.bind(ps.emit(s,drop),[a],Some("rain"))?;
    let first=trackStep(tagged)?;
    let empty=trackStep(first)?;
    return Ok(first.contacts.map(fn(h)=>h.heading)==[r.point(0f64,0f64,1f64)]&&first.contacts==empty.contacts);
}
fn test_receiving_track_consumes_only_new_contacts()->Bool {return tracked()==Ok(true);}
