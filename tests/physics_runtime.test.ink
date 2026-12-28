module StudioPhysicsRuntimeTests;
import "../src/physics_runtime.ink" as rt;
import "../src/physics_groups.ink" as b;
import "../src/physics_colliders.ink" as h;
import "../src/physics_joints.ink" as j;
import "../src/physics_mechanics.ink" as m;
import "../src/physics_world.ink" as w;
import "../src/physics_cloth.ink" as cloth;
import "../src/physics_stamps.ink" as coat;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;

// Original W.runtime.create, schedule, step, query and checkpoint at
// ee23e527e767bd90a47edc8a817c6774dbfd7a83. No replacement contact solver
// or analytic cloth substitute is used for these multi-system scenarios.
fn close(a:f64,d:f64)->Bool {return g.abs(a-d)<1e-7f64;}
fn canopy()->rt.Fabric {
    let at=r.point(-1f64,1f64,-1f64);
    let u=r.point(2f64,0f64,0f64);
    let v=r.point(0f64,0f64,2f64);
    let grid=cloth.Spec{..w.fabricGrid(at,u,v),nu:3,nv:3,stretch:0.001f64,shear:0.001f64};
    let anchors=[w.fixed("a",0,at),w.fixed("b",2,r.add(at,u)),w.fixed("c",6,r.add(at,v)),w.fixed("d",8,r.add(r.add(at,u),v))];
    let rain=w.Collector{..w.collector(0.08f64),rain:0.035f64,density:160f64};
    let tarp=w.Shape{..w.sheet("tarp",grid),mass:2f64,attachments:anchors,water:rain};
    return rt.deformables(w.Config{..w.settings(),ground:-2f64,damping:4f64},[tarp]);
}
fn crane()->rt.Rigid {
    let raw=b.box("crate",r.point(-1.5f64,1.8f64,0f64),r.point(0.18f64,0.2f64,0.16f64));
    let crate=b.Body{..raw,mass:3f64,velocity:r.point(12f64,-12f64,0f64)};
    let cap=h.capsule(r.zero(),r.point(0f64,0.3f64,0f64),0.1f64);
    let toe=h.offsetBox(r.point(0.08f64,0.08f64,0.08f64),r.point(-0.14f64,0.04f64,0f64),0.4f64);
    let foot=b.rigid("foot",r.zero(),[toe,cap]);
    let stop=b.Body{..b.box("stop",r.point(-0.15f64,1.44f64,0f64),r.point(0.12f64,0.48f64,0.2f64)),mass:2f64};
    let mount=j.mount("boom","fixed","foot","crate",r.point(0.82f64,-0.32f64,0f64));
    return rt.mechanics(m.Config{..m.settings([crate,foot,stop]),gravity:r.zero(),ground:-2f64,joints:[mount],
        drag:0f64,measure:true,impacts:true,deformables:["fabric/surfaces"]});
}
fn edge(delay:u32)->rt.Connection {return rt.Connection{..rt.connect("rig/deformable-loads","fabric/loads"),delay:delay};}
fn yard(delay:u32)->rt.Scene {
    return rt.Scene{..rt.scene(0.05f64),rigs:[crane()],fabrics:[canopy()],connections:[edge(delay)]};
}
fn sample(run:rt.Run)->w.Body {return rt.motion(run,"fabric","tarp");}
fn center(run:rt.Run)->r.Point {return sample(run).motion.positions.at_or(4,r.zero());}
record Landing {first:rt.Run,after:rt.Run,}
fn savedLanding()->Result<Landing,String> {
    let src=yard(0);
    let run=rt.create(src)?;
    let first=rt.step(run)?;
    let saved=rt.checkpoint(first);
    let resumed=rt.restore(src,saved)?;
    let after=rt.step(resumed)?;
    return Ok(Landing{first:first,after:after});
}
fn restoredImpact()->Result<Bool,String> {
    let result=savedLanding()?;
    let end=rt.advance(result.after,4)?;
    let live=rt.advance(result.first,4)?;
    return Ok(landing(result.first,result.after) && sample(end).load.impulse.y==0f64 &&
        close(center(end).y,0.9303567409515381f64) && rt.checkpoint(end)==rt.checkpoint(live));
}
fn landing(first:rt.Run,after:rt.Run)->Bool {
    let s=rt.mechanicsState(first,"rig");
    let load=s.loads.at_or(0,w.direct("",0,r.zero()));
    let foot=rt.body(first,"rig","foot");
    return length(s.impacts)==2 && !s.limited && length(s.loads)==1 && load.nodes==[1,4,3] &&
        close(load.impulse.y,-48f64) && load.body=="foot" && close(foot.velocity.x,10.066666666666666f64) &&
        close(foot.velocity.y,-6.8f64) && sample(first).load.impulse.y==0f64 &&
        close(center(first).y,0.9872923493385315f64) && close(center(after).y,0.18463528156280518f64) &&
        close(sample(after).load.impulse.y,-48f64);
}
fn passed(q:Result<Bool,String>)->Bool {return q.fold(fn(ok)=>ok,fn(e)=>false);}
fn test_compound_body_hits_cart_then_wet_cloth_with_one_tick_load_and_resume()->Bool {
    return passed(restoredImpact());
}

fn delayed()->Result<Bool,String> {
    let src=yard(2);
    let start=rt.create(src)?;
    let one=rt.step(start)?;
    let resumed=rt.restore(src,rt.checkpoint(one))?;
    let second=rt.step(resumed)?;
    let third=rt.step(second)?;
    return Ok(sample(second).load.impulse.y==0f64 && close(center(second).y,0.9549705982208252f64) &&
        close(sample(third).load.impulse.y,-48f64) && close(center(third).y,0.2893545627593994f64));
}
fn test_two_slot_delay_buffers_the_load_across_restore()->Bool {return passed(delayed());}
fn wheelScene()->rt.Scene {
    let shape=b.box("wheel",r.point(-0.3f64,1.34f64,0f64),r.point(0.15f64,0.29f64,0.15f64));
    let wheel=b.Body{..shape,velocity:r.point(2f64,0f64,0f64)};
    let force=m.Force{..m.force("hub","wheel","wheel"),axis:r.point(1f64,0f64,0f64),input:1f64};
    let cfg=m.Config{..m.settings([wheel]),forces:[force],contacts:true,drag:0f64,ground:-2f64,deformables:["fabric/surfaces"]};
    let traffic=rt.connect("rig/contacts","fabric/traffic");
    return rt.Scene{..yard(0),rigs:[rt.mechanics(cfg)],connections:[traffic,edge(0)]};
}
fn rolling()->Result<Bool,String> {
    let start=rt.create(wheelScene())?;
    let a=rt.step(start)?;
    let second=rt.step(a)?;
    let last=rt.step(second)?;
    let marks=rt.mechanicsState(a,"rig").tracks;
    let travel=marks.map(fn(t)=>t.weight);
    return Ok(marks.map(fn(t)=>t.support)==["tarp"] && close(travel.at_or(0,0f64),0.1025f64) &&
        sample(a).load.traffic==0 && close(rt.body(a,"rig","wheel").position.x,-0.1975f64) &&
        sample(second).load.traffic==1 && close(sample(second).load.impulse.y,-0.64132875f64) &&
        close(center(second).y,0.9385366439819336f64) && sample(last).load.traffic==1 &&
        close(sample(last).load.impulse.y,-0.645007003466749f64) && close(center(last).y,0.8521039485931396f64));
}
fn test_wheel_traction_and_the_tarp_receive_distinct_distance_and_reaction_events()->Bool {return passed(rolling());}
fn pegScene()->rt.Scene {
    let box=b.box("bar",r.point(1f64,1f64,0f64),r.point(0.1f64,0.2f64,0.1f64));
    let bar=b.Body{..box,entity:"boom",angular:r.point(0f64,2f64,0f64),velocity:r.point(0.5f64,0f64,0f64)};
    let rig=rt.mechanics(m.Config{..m.settings([bar]),drag:0f64,gravity:r.zero()});
    let line=w.rope("tether",[r.point(0f64,2f64,0f64),r.point(1.5f64,0.5f64,0f64)]);
    let anchor=w.socket("peg",0,"boom","peg",r.point(0f64,0.1f64,0f64));
    let fabric=rt.deformables(w.Config{..w.settings(),ground:-1f64},[w.Shape{..line,attachments:[anchor]}]);
    let socket=w.Pose{entity:"boom",socket:"peg",point:r.point(0.5f64,0.1f64,0f64),rotation:r.identity()};
    return rt.Scene{..rt.scene(0.05f64),rigs:[rig],fabrics:[fabric],poses:[socket]};
}
fn pinned(run:rt.Run)->r.Point {return rt.motion(run,"fabric","tether").motion.positions.at_or(0,r.zero());}
fn peg()->Result<Bool,String> {
    let initial=rt.create(pegScene())?;
    let first=rt.step(initial)?;
    let second=rt.step(first)?;
    let third=rt.step(second)?;
    let tail=rt.motion(third,"fabric","tether").motion.positions.at_or(1,r.zero());
    return Ok(close(pinned(initial).x,0.5f64) && close(pinned(initial).y,0.2f64) &&
        close(pinned(first).x,1.5f64) && close(pinned(first).y,1.2000000476837158f64) &&
        close(pinned(second).x,1.522502064704895f64) && close(pinned(second).z,-0.04991670697927475f64) &&
        close(pinned(third).z,-0.09933466464281082f64) && close(tail.x,3.530540943145752f64) &&
        close(tail.y,1.9276514053344727f64) && close(tail.z,-0.007667908910661936f64));
}
fn test_authored_socket_at_creation_then_shared_previous_rigid_pose_each_tick()->Bool {return passed(peg());}
fn receipt()->rt.Command {
    let square=coat.rect(coat.uv(0.1f64,0.1f64),coat.uv(0.9f64,0.9f64));
    let edit=coat.paint("paint",coat.rgb(16761856),coat.rectangle(square));
    return rt.stamp(1,"fabric","tarp","",edit);
}
fn pendingScene()->Result<rt.Run,String> {
    let start=rt.create(yard(0))?;
    let later=rt.impulse(2,"rig","stop",r.point(0f64,2f64,0f64),r.zero());
    let staged=rt.schedule(start,[later,receipt()])?;
    return rt.step(staged);
}
fn outcome(after:rt.Run)->Bool {
    let p=rt.surfaceState(after,"fabric","tarp",coat.uv(0.5f64,0.5f64)).fold(fn(v)=>v,fn(e)=>coat.emptySample());
    return after.frame.events.map(fn(evt)=>evt.kind)==["impulse","deformable-contact"] &&
        after.frame.history.map(fn(evt)=>evt.kind)==["surface-stamped","impulse","deformable-contact"] &&
        close(rt.body(after,"rig","stop").position.y,1.57f64) && p.chart=="fabric/tarp/sheet" &&
        close(coat.get(p,"paint").color.y,0.7686274509803922f64);
}
fn actions()->Result<Bool,String> {
    let first=pendingScene()?;
    let saved=rt.checkpoint(first);
    let resumed=rt.restore(saved.world,saved)?;
    let after=rt.step(resumed)?;
    let replay=rt.step(rt.reset(after))?;
    return Ok(length(first.frame.pending)==1 && length(after.frame.pending)==0 && outcome(after) &&
        rt.checkpoint(after)==rt.checkpoint(replay) && rt.reset(first).frame.tick==0);
}
fn test_pending_impulse_and_stamp_survive_resume_and_reset_in_commit_order()->Bool {return passed(actions());}

fn shelter()->rt.Scene {
    let slab=b.box("block",r.point(-0.3f64,0.8f64,-0.1f64),r.point(0.4f64,0.3f64,0.4f64));
    let block=b.Body{..slab,rotation:g.rot(r.point(0f64,1f64,0f64),0.5f64),fixed:true};
    let cap=h.capsule(r.point(0f64,0f64,-0.7f64),r.point(0f64,0f64,0.7f64),0.15f64);
    let rail=b.Body{..b.rigid("rail",r.point(0.8f64,0.9f64,0f64),[cap]),fixed:true};
    let rig=rt.mechanics(m.Config{..m.settings([block,rail]),ground:-0.5f64});
    let cover=rt.Fabric{..canopy(),config:w.Config{..canopy().config,ground:-3f64},
        clearance:"rig/clearance",supports:["rig/support"]};
    return rt.Scene{..rt.scene(0.05f64),rigs:[rig],fabrics:[cover]};
}
fn resting()->Result<Bool,String> {
    let start=rt.create(shelter())?;
    let a=rt.step(start)?;
    let second=rt.step(a)?;
    let third=rt.step(second)?;
    return contacts(a,second,third);
}
fn contacts(a:rt.Run,second:rt.Run,third:rt.Run)->Result<Bool,String> {
    let p=r.point(0f64,1f64,0f64);
    let heights=rt.support(a,"fabric",p,-4f64,2f64,"")?;
    let skipped=rt.support(third,"fabric",p,-4f64,2f64,"tarp")?;
    let rows=heights.map(fn(hit)=>hit.point.y);
    return Ok(close(center(a).y,1.5598986148834229f64) && close(center(second).y,1.197155475616455f64) &&
        close(center(third).y,1.1399999856948853f64) && a.frame.events.map(fn(e)=>e.contact)==["block"] &&
        length(second.frame.events)==0 && third.frame.events.map(fn(e)=>e.contact)==["block"] &&
        heights.map(fn(hit)=>hit.shape)==["tarp","block","ground"] && close(rows.at_or(0,0f64),1.6044704356791555f64) &&
        rows.drop(1)==[1.1f64,-0.5f64] && skipped.map(fn(hit)=>hit.shape)==["block","ground"]);
}
fn test_cloth_clearance_over_a_turned_box_and_capsule_merges_support_and_releases_then_returns()->Bool {
    return passed(resting());
}
fn registered()->Result<rt.Recording,String> {
    let old=rt.factory("knit",4,"deformables");
    let book=rt.register(rt.builtin(),old)?;
    let newer=rt.register(book,rt.factory("knit",7,"mechanics"))?;
    let fabric=rt.Fabric{..canopy(),kind:"knit"};
    let src=rt.Scene{..rt.scene(0.05f64),fabrics:[fabric],historyLimit:1};
    let initial=rt.createWith(newer,src)?;
    let pending=rt.schedule(initial,[receipt(),receipt()])?;
    let after=rt.step(pending)?;
    return Ok(rt.recording(after));
}
fn replayEdits()->Result<Bool,String> {
    let log=registered()?;
    let exact=rt.verify(log)?;
    let altered=rt.Checkpoint{..log.end,frame:rt.Frame{..log.end.frame,dropped:0}};
    let mismatch=rt.verify(rt.Recording{..log,end:altered})?;
    let end=rt.replay(log)?;
    return Ok(exact && !mismatch && sameLog(end,log));
}
fn sameLog(end:rt.Run,log:rt.Recording)->Bool {
    let frozen=rt.fork(end);
    return rt.registration(log.registry,"knit",0).revision==4 &&
        rt.registration(log.registry,"knit",7).operator=="mechanics" && end.frame.dropped==1 &&
        length(end.frame.history)==1 && length(end.frame.events)==2 && rt.reset(frozen)==frozen &&
        length(rt.recording(frozen).commands)==0 && rt.checkpoint(frozen)==log.end;
}
fn test_registration_first_revision_recording_alias_and_history_limit()->Bool {return passed(replayEdits());}
fn rejected(q:Result<rt.Run,String>)->Bool {return q.fold(fn(v)=>false,fn(e)=>true);}
fn rejects()->Result<Bool,String> {
    let src=yard(2);
    let active=rt.create(src)?;
    let tick=rt.step(active)?;
    let saved=rt.checkpoint(tick);
    let corrupt=rt.Frame{..saved.frame,delays:[rt.Queue{pending:[]}]};
    let duplicate=rt.register(rt.builtin(),rt.factory("mechanics",1,"mechanics")).fold(fn(v)=>false,fn(e)=>true);
    let invalid=rt.Command{..receipt(),tick:2,system:"missing"};
    return Ok(duplicate && rejected(rt.restore(src,rt.Checkpoint{..saved,frame:corrupt})) &&
        rejected(rt.schedule(active,[receipt(),invalid])) && rejected(rt.schedule(tick,[receipt()])) &&
        rejected(rt.create(rt.Scene{..src,connections:[edge(2),edge(0)]})) &&
        rejected(rt.create(rt.Scene{..src,connections:[rt.connect("rig/contacts","fabric/loads")]})) &&
        rejected(rt.create(rt.Scene{..src,rigs:[crane(),crane()]})) &&
        rejected(rt.create(rt.Scene{..src,fabrics:[rt.Fabric{..canopy(),revision:2}]})) &&
        rejected(rt.create(rt.Scene{..src,historyLimit:0})) && length(active.frame.pending)==0);
}
fn test_unavailable_factory_duplicate_or_mismatched_ports_and_corrupt_delay_or_action_are_atomic()->Bool {
    return passed(rejects());
}

fn fullReplay()->Result<Bool,String> {
    let log=recordedScene()?;
    let after=rt.replay(log)?;
    return Ok(rt.checkpoint(after)==log.end && after.frame.tick==2 && outcome(after) &&
        close(center(after).y,0.18463528156280518f64));
}
fn recordedScene()->Result<rt.Recording,String> {
    let first=pendingScene()?;
    let end=rt.step(first)?;
    return Ok(rt.recording(end));
}
fn test_replay_matches_the_original_two_tick_impact_recording_with_scheduled_edits()->Bool {
    return passed(fullReplay());
}
fn nestedSupport()->Result<Bool,String> {
    let spec=shelter();
    let first=spec.fabrics.at_or(0,canopy());
    let grid=cloth.Spec{..cloth.defaults(),nu:3,nv:3,at:r.point(-1f64,2f64,-1f64),
        u:r.point(2f64,0f64,0f64),v:r.point(0f64,0f64,2f64)};
    let awning=rt.deformables(w.Config{..w.settings(),system:"awning",ground:-3f64},[w.sheet("over",grid)]);
    let second=rt.Fabric{..awning,supports:["fabric/support"]};
    let scene=rt.Scene{..spec,fabrics:[first,second]};
    let active=rt.create(scene)?;
    let p=r.point(0f64,1f64,0f64);
    let all=rt.support(active,"awning",p,-4f64,3f64,"")?;
    let skipped=rt.support(active,"awning",p,-4f64,3f64,"tarp")?;
    let names=skipped.map(fn(hit)=>hit.shape);
    return Ok(length(all)==14 && names==["over","over","over","over","over","over","block","ground"] &&
        close(all.map(fn(hit)=>hit.point.y).at_or(7,0f64),1.04f64));
}
fn test_shared_support_preserves_all_touching_faces_and_excludes_across_fields()->Bool {
    return passed(nestedSupport());
}

fn modelPorts()->Result<Bool,String> {
    let src=wheelScene();
    let plan=rt.modelInterface(src)?;
    let active=rt.create(src)?;
    return Ok(plan.ports.inputs.map(fn(q)=>q.path)==["rig/force.hub","fabric/loads","fabric/traffic"] &&
        plan.ports.inputs.map(fn(q)=>q.initial)==[1f64,0f64,0f64] &&
        plan.ports.outputs.map(fn(q)=>q.path)==["rig/contacts","rig/deformable-loads"] &&
        rejected(rt.schedule(active,[rt.input(1,"fabric","traffic",1f64)])) &&
        rejected(rt.schedule(active,[rt.input(1,"rig","contacts",1f64)])));
}
fn test_model_interface_ports_validate_live_input()->Bool {return passed(modelPorts());}
fn checkedWheel()->Result<rt.Run,String> {
    let active=rt.create(wheelScene())?;
    let pushed=rt.schedule(active,[rt.input(1,"rig","force.hub",0.25f64)])?;
    return rt.step(pushed);
}
fn checkedReplay()->Result<Bool,String> {
    let end=checkedWheel()?;
    let replayed=rt.replay(rt.recording(end))?;
    return Ok(rt.checkpointsEqual(rt.checkpoint(end),rt.checkpoint(replayed)) &&
        !rt.checkpointsEqual(rt.checkpoint(rt.reset(end)),rt.checkpoint(end)));
}
fn test_force_command_is_retained_and_replayed_through_the_model_interface()->Bool {return passed(checkedReplay());}
