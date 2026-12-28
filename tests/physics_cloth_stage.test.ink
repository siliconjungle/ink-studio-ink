module StudioPhysicsClothStageTests;
import "../src/physics_cloth_stage.ink" as panel;
import "../src/physics_cloth.ink" as cloth;
import "../src/physics_solver.ink" as solver;
import "../src/physics_review.ink" as review;
import "../src/physics_clip.ink" as delta;
import "../src/animation_curve_binding.ink" as curve;
import "../src/animation_skin.ink" as skin;
import "../src/animation_skin_pose.ink" as live;
import "../src/deform_splats.ink" as d;
import "../src/splats_growth.ink" as growth;
import "../src/rig.ink" as r;

// ee23e527 ks-xpbd.bindStroke / p02-curve-pose-drivers.chart.
// The endpoints sit in intact cells but the midpoint crosses link 5.
fn sheet()->cloth.Sheet {
    let o=cloth.Spec{..cloth.defaults(),nu:4,nv:2,at:r.point(0f64,1f64,0f64),u:r.point(3f64,0f64,0f64),
        v:r.point(0f64,-1f64,0f64),tear:1.2f64};
    return cloth.cloth(o,cloth.leftEdge(o),[]);
}
fn surface()->Result<curve.Surface,String> {
    var data:Buffer<f32>=buffer_fill(112,0.0);
    for i in 3..6 {
        let q=i*16;
        data=data.set(q+3,1.0).set(q+12,0.085).set(q+13,0.1).set(q+15,-1048580.0);
    }
    let world=d.World{data:data.freeze(),frames:[],rows:[]};
    let state=live.bind(world,skin.Selection{ids:[6],weights:[skin.zero()]},skin.palette(1),false)?;
    return Ok(curve.Surface{state:state,clips:[],stations:[],rest:[],normals:[],timing:[],pattern:[]});
}
fn site(u:f64)->panel.Site {return panel.Site{u:u,v:0.5f64,offset:0.1f64};}
fn attached(s:cloth.Sheet)->Result<panel.Panel,String> {
    let base=panel.panel(s,0,cloth.binding(s,1,fn(u,v)=>[1,2,3]));
    let stroke=panel.bindStroke(base,[site(0.1f64),site(0.9f64)],3,[curve.segment(0,0.085f64,1f64)])?;
    let o=growth.Growth{bridge:true,offset:0f64,lift:0.2f64,lean:0f64,bend:0f64,heading:0f64,height:0f64};
    return panel.bindGrowth(stroke,[site(0.1f64),site(0.9f64)],o,2,4,[curve.segment(0,0.085f64,1f64),curve.segment(1,0.085f64,1f64)]);
}
fn take(s:cloth.Sheet)->Result<review.Clip,String> {
    let roles:List<String>=buffer_fill(8,"free").freeze();
    let h=review.Header{nu:4,nv:2,fps:30,regions:roles,sourceTime:0f64};
    let rest=cloth.restPose(s);
    return review.clip(h,[rest,rest.map(fn(p)=>r.point(p.x,p.y,4f64))]);
}
fn packedClip(s:cloth.Sheet)->Result<review.Clip,String> {
    let original=take(s)?;
    let packed=delta.packCompact(original,0.001f64)?;
    return delta.openCompact(packed);
}
fn rebind()->Result<Bool,String> {
    let s=sheet();
    let sim=solver.sim(s.net,solver.defaults());
    let p=attached(s)?;
    let stage=surface()?;
    let torn=panel.draw(p,solver.breakLink(sim,5,1.2f64).motion,stage)?;
    let before=torn.surface.state.world.data;
    let clip=packedClip(s)?;
    let restored=panel.playback(torn.panel,clip,1f64/60f64,torn.surface)?;
    let after=restored.surface.state.world.data;
    return Ok(before.at_or(51,1.0)==0.0 && before.at_or(67,0.0)==1.0 &&
        after.at_or(51,0.0)==1.0 && after.at_or(48,0.0)==1.5 && after.at_or(50,0.0)==1.9 &&
        after.at_or(2,0.0)==2.0 && after.at_or(7,0.0)==2.0 && after.at_or(66,0.0)==1.9 &&
        restored.surface.state.rows==[1]);
}
fn test_tearing_the_midpoint_hides_only_stroke_then_bake_rebinds_both()->Bool {
    return rebind().fold(fn(v)=>v,fn(e)=>false);
}
fn restoreRoot(s:cloth.Sheet,initial:panel.Presentation,other:solver.Simulation)->Result<Bool,String> {
    let lost=solver.breakLink(other,s.edge,1.2f64);
    let torn=panel.draw(initial.panel,lost.motion,initial.surface)?;
    let clipped=torn.surface.state.world.data;
    let restored=solver.restoreMotion(lost,other.motion)?;
    let drawn=panel.draw(torn.panel,restored.motion,torn.surface)?;
    let data=drawn.surface.state.world.data;
    return Ok(initial.surface.state.world.data.at_or(51,0.0)==1.0 && clipped.at_or(51,1.0)==0.0 &&
        clipped.at_or(67,1.0)==0.0 && clipped.at_or(83,1.0)==0.0 && data.at_or(51,0.0)==1.0 &&
        data.at_or(67,0.0)==1.0 && data.at_or(83,0.0)==1.0 && restored.torn==1);
}
fn rootCut()->Result<Bool,String> {
    let prefix=cloth.proxy(sheet(),[]);
    let s=cloth.shared(prefix.net,sheet());
    let sim=solver.sim(s.net,solver.defaults());
    let p=attached(s)?;
    let stage=surface()?;
    let other=solver.breakLink(sim,0,1.2f64);
    let initial=panel.draw(p,other.motion,stage)?;
    return restoreRoot(s,initial,other);
}
fn test_shared_sheet_checks_own_edges_and_restores_every_stitch_row()->Bool {
    return rootCut().fold(fn(v)=>v,fn(e)=>false);
}

// Original ArtDirection.time at 10 Hz, with two 12.5 ms substeps per
// update. A sphere breaks a seam during a held presentation interval.
fn pinned(t:f64)->solver.Drive {
    let ball=solver.Sphere{center:r.point(0.9f64,0.1f64,0.2f64),radius:0.35f64};
    return solver.Drive{..solver.idle(),pins:[r.point(t,1f64,0f64),r.point(t,0f64,0f64)],spheres:[ball]};
}
fn next(q:panel.Playback,time:f64)->Result<panel.Playback,String> {
    return panel.update(q,0.025f64,time,10f64,fn(m,t)=>pinned(t));
}
fn cadence()->Result<Bool,String> {
    let s=sheet();
    let p=attached(s)?;
    let stage=surface()?;
    let opts=solver.Options{..solver.defaults(),fixed:true,substepPins:true,damp:0.2f64,substeps:2};
    let q=panel.begin(p,stage,solver.sim(s.net,opts));
    let first=next(q,0.025f64)?;
    let held=next(first,0.05f64)?;
    let again=next(held,0.075f64)?;
    let end=next(again,0.1f64)?;
    return Ok(first.sim.torn==0 && held.sim.torn==1 && first.surface.state.world.data==again.surface.state.world.data &&
        held.sim.motion.positions.at_or(1,r.zero()).z== -0.06213625892996788f64 &&
        f64_from_f32(first.surface.state.world.data.at_or(2,0.0))== -0.11331760883331299f64 &&
        f64_from_f32(end.surface.state.world.data.at_or(2,0.0))== -0.1974438726902008f64);
}
fn test_moving_collared_sheet_keeps_solving_while_render_cadence_holds_a_frame()->Bool {
    return cadence().fold(fn(v)=>v,fn(e)=>false);
}
fn sharedClock()->Result<Bool,String> {
    let o=sheet().spec;
    let mounted=cloth.mount(solver.sim(solver.empty(),solver.defaults()),o,cloth.leftEdge(o),[]);
    let p=attached(mounted.sheet)?;
    let stage=surface()?;
    let first=next(panel.begin(p,stage,mounted.sim),0.05f64)?;
    let host=solver.step(first.sim,0.025f64,0.1f64,pinned(0.1f64));
    let end=panel.publish(first,host,0.1f64,10f64)?;
    return Ok(first.sim.motion==mounted.sim.motion && end.sim.motion==host.motion &&
        first.surface.state.world.data!=end.surface.state.world.data);
}
fn test_first_sheet_on_shared_clock_draws_only_the_host_motion()->Bool {
    return sharedClock().fold(fn(v)=>v,fn(e)=>false);
}

fn breeze(p:r.Point,t:f64,z:f64)->r.Point {return r.point(0f64,0f64,z+t+p.x);}
fn sceneWind(s:solver.Simulation,dt:f64,t:f64,z:f64)->solver.Simulation {
    return solver.stepEnvironment(s,dt,t,fn(m,at)=>solver.idle(),fn(p,at)=>breeze(p,at,z),fn(p)=>1f64);
}
fn blow(q:panel.Playback,t:f64,z:f64)->Result<panel.Playback,String> {
    return panel.updateScene(q,0.025f64,t,0f64,fn(s,dt,at)=>sceneWind(s,dt,at,z));
}
fn windPresentation()->Result<Bool,String> {
    let s=sheet();
    let p=attached(s)?;
    let stage=surface()?;
    let opts=solver.Options{..solver.defaults(),gravity:r.zero(),substeps:2};
    let first=blow(panel.begin(p,stage,solver.sim(s.net,opts)),0.025f64,2f64)?;
    let next=blow(first,0.05f64,-4f64)?;
    let a=first.surface.state.world.data;
    let b=next.surface.state.world.data;
    return Ok(f64_from_f32(a.at_or(2,0.0))==0.00966818816959858f64 && a.at_or(7,0.0)==2.0 &&
        f64_from_f32(b.at_or(2,0.0))==0.006749792490154505f64 &&
        f64_from_f32(b.at_or(34,0.0))==0.04417358338832855f64 &&
        f64_from_f32(b.at_or(10,0.0))==0.0004371203831396997f64);
}
fn test_scene_wind_change_updates_live_dabs_and_covariance()->Bool {
    return windPresentation().fold(fn(ok)=>ok,fn(e)=>false);
}
