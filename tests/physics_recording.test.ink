module StudioPhysicsRecordingTests;
import "../src/physics_runtime.ink" as rt;
import "../src/physics_groups.ink" as b;
import "../src/physics_mechanics.ink" as m;
import "../src/rig.ink" as r;

fn passed(v:Result<Bool,String>)->Bool {return v.fold(fn(ok)=>ok,fn(e)=>false);}
fn rejected(q:Result<rt.Run,String>)->Bool {return q.fold(fn(v)=>false,fn(e)=>true);}
fn dock()->rt.Scene {
    let raw=b.box("raft",r.point(0f64,2f64,0f64),r.point(0.1f64,0.1f64,0.1f64));
    let cfg=m.Config{..m.settings([b.Body{..raw,mass:2f64}]),gravity:r.zero(),drag:0f64};
    return rt.Scene{..rt.scene(0.1f64),id:"dock",seed:41f64,rigs:[rt.mechanics(cfg)]};
}
fn start()->Result<rt.Run,String> {
    let p=rt.watch("center","rig","raft","position",[0,1,2,3,5]);
    let missing=rt.watch("missing","rig","raft","unknown",[2]);
    return rt.createRecorded(rt.builtin(),dock(),[p,missing]);
}
fn push(tick:u32)->rt.Command {return rt.impulse(tick,"rig","raft",r.point(0f64,2f64,0f64),r.zero());}
// ee23e527, pu4 mechanics with pud run records. Submit twice at tick 1
// in reverse execution order and retain an unapplied command at the end.
fn logged()->Result<rt.Recording,String> {
    let run=start()?;
    let first=rt.step(run)?;
    let staged=rt.schedule(first,[rt.revise(3,"reviewed")])?;
    let ready=rt.schedule(staged,[push(2)])?;
    let end=rt.advance(ready,5)?;
    let queued=rt.schedule(end,[push(6)])?;
    return Ok(rt.recording(queued));
}
fn evidence(log:rt.Recording)->Bool {
    let e=log.evidence;
    let observations=e.observations;
    return e.submissions==[rt.Submission{tick:1,count:2},rt.Submission{tick:5,count:1}] &&
        e.actions.map(fn(a)=>a.tick)==[2,3] && e.revisions.map(fn(v)=>v.tick)==[0,3] &&
        e.timing.steps==[rt.Cadence{system:"rig",calls:5,seconds:0.5f64}] &&
        observations.map(fn(o)=>o.status)==["ok","ok","ok","missing","ok","ok"] &&
        observations.map(fn(o)=>o.value.y)==[2f64,2f64,2.1f64,0f64,2.2f64,2.4000000000000004f64];
}
fn replayed()->Result<Bool,String> {
    let log=logged()?;
    let result=rt.verification(log)?;
    let next=rt.replay(log)?;
    return Ok(result.status=="verified" && result.scene=="dock" && result.seed==41f64 &&
        result.fromTick==0 && result.toTick==5 && result.revisions==2 && result.actions==2 &&
        result.observations==6 && evidence(log) && rt.recording(next)==log &&
        rt.commandCounts(next)==rt.Counts{scheduled:3,applied:2,pending:1});
}
fn test_record_replays_live_pose_missing_path_revision_and_applied_action_counts()->Bool {return passed(replayed());}
fn scrub()->Result<Bool,String> {
    let log=logged()?;
    let zero=rt.openRecording(log)?;
    let one=rt.step(zero)?;
    let saved=rt.checkpoint(one);
    let resumed=rt.openRecordingFrom(log,saved)?;
    if length(zero.frame.pending)!=0 || saved.frame.pending!=[push(2),rt.revise(3,"reviewed")] ||
        rt.checkpoint(resumed)!=saved {return Ok(false);}
    return continueScrub(resumed,log.end);
}
fn continueScrub(resumed:rt.Run,end:rt.Checkpoint)->Result<Bool,String> {
    let three=rt.advance(resumed,3)?;
    let five=rt.advance(rt.fork(three),5)?;
    let reset=rt.reset(three);
    return Ok(rt.commandCounts(three).applied==2 && length(three.frame.pending)==0 &&
        rt.checkpoint(five)==end && reset.plan.scene.revision=="" && reset.frame.tick==1 &&
        rt.commandCounts(reset).pending==2 && length(reset.playback)==0);
}
fn test_open_from_saved_tick_skips_that_submission_and_fork_keeps_only_future_batches()->Bool {return passed(scrub());}
fn invalid()->Result<Bool,String> {
    let log=logged()?;
    let origin=log.origin;
    let e=log.evidence;
    let late=rt.Evidence{..e,submissions:[rt.Submission{tick:2,count:3}]};
    let after=rt.Checkpoint{..origin,frame:rt.Frame{..origin.frame,tick:6}};
    let wrong=rt.Checkpoint{..origin,world:rt.Scene{..origin.world,seed:42f64}};
    return Ok(rejected(rt.openRecordingFrom(log,after)) && rejected(rt.openRecordingFrom(log,wrong)) &&
        rejected(rt.openRecording(rt.Recording{..log,end:rt.Checkpoint{..log.end,version:2}})) &&
        rejected(rt.replay(rt.Recording{..log,evidence:late})) &&
        rejected(rt.openRecording(rt.Recording{..log,evidence:rt.Evidence{..e,submissions:e.submissions.take(1)}})));
}
fn test_outside_checkpoint_invalid_endpoint_and_malformed_submission_fail_before_playback()->Bool {return passed(invalid());}
fn diverges(log:rt.Recording,kind:String,tick:u32)->Bool {
    return rt.verification(log).fold(fn(v)=>v.status=="diverged" && v.mismatch.kind==kind && v.mismatch.tick==tick,fn(e)=>false);
}
fn discrepancies()->Result<Bool,String> {
    let log=logged()?;
    let e=log.evidence;
    let obs=e.observations.map(fn(o)=>if o.tick==2 {rt.Observation{..o,value:r.zero()}} else {o});
    let actions=e.actions.map(fn(a)=>rt.Actions{..a,time:44f64});
    let revisions=e.revisions.take(1);
    let stale=rt.Evidence{..e,observations:obs,revisions:revisions,timing:rt.Timing{..e.timing,steps:[]}};
    let edited=rt.Recording{..log,evidence:rt.Evidence{..stale,actions:actions}};
    let wrong=rt.Checkpoint{..log.end,world:rt.Scene{..log.end.world,revision:"stale"}};
    return Ok(diverges(edited,"actions",2) && rejected(rt.replay(edited)) &&
        diverges(rt.Recording{..log,evidence:stale},"observation",2) &&
        diverges(rt.Recording{..log,evidence:rt.Evidence{..e,revisions:revisions}},"scene-revision",3) &&
        diverges(rt.Recording{..log,evidence:rt.Evidence{..e,timing:stale.timing}},"timing",5) &&
        diverges(rt.Recording{..log,end:wrong},"checkpoint",5));
}
fn test_verify_reports_earliest_discrepancy_with_actions_before_observations_on_tie()->Bool {return passed(discrepancies());}
fn branches()->Result<Bool,String> {
    let initial=start()?;
    let zero=rt.verification(rt.recording(initial))?;
    let three=rt.advance(initial,3)?;
    let five=rt.advance(rt.fork(three),5)?;
    let resumed=rt.verification(rt.recording(five))?;
    return Ok(zero.observations==1 && zero.revisions==1 && zero.actions==0 &&
        resumed.fromTick==3 && resumed.observations==2 && resumed.status=="verified");
}
fn legacyHistory()->Result<Bool,String> {
    let legacy=rt.create(rt.Scene{..dock(),historyEnabled:false})?;
    let pending=rt.schedule(legacy,[push(1)])?;
    let tick=rt.step(pending)?;
    let status=rt.verification(rt.recording(tick))?;
    return Ok(status.status=="verified" && status.actions==0 && status.revisions==0 && status.observations==0 &&
        length(tick.frame.events)==1 && length(tick.frame.history)==0);
}
fn test_zero_length_fork_and_legacy_without_history_use_distinct_evidence_counts()->Bool {return passed(branches()) && passed(legacyHistory());}
fn test_reject_invalid_registries_and_fractional_seed_before_create()->Bool {
    let f=rt.factory("dock",1,"mechanics");
    return rejected(rt.createWith(rt.Registry{rows:[f,f]},dock())) && rejected(rt.create(rt.Scene{..dock(),seed:1.5f64}));
}
fn authored()->Result<Bool,String> {
    let q=rt.Scene{..dock(),commands:[push(2),rt.revise(1,"opening")]};
    let world=rt.validateWith(rt.builtin(),q)?;
    let item=rt.watch("center","rig","raft","position",[2,1,2,0]);
    let initial=rt.createRecorded(rt.builtin(),world,[item])?;
    let done=rt.advance(initial,2)?;
    let log=rt.recording(done);
    let result=rt.verification(log)?;
    return Ok(result.status=="verified" && result.actions==2 && result.observations==3 &&
        log.commands==[] && log.evidence.submissions==[] && log.origin.frame.pending==[rt.revise(1,"opening"),push(2)] &&
        log.evidence.observations.map(fn(o)=>o.tick)==[0,1,2] && rejected(rt.create(rt.Scene{..q,commands:[push(0)]})));
}
fn test_authored_commands_are_origin_pending_and_unsorted_observation_ticks_are_distinct()->Bool {return passed(authored());}
