module Studio.SceneCameraControl;
import "scene_camera_staging.ink" as stage;
import "scene_camera_track.ink" as track;
import "portlens_frames.ink" as frames;
import "portlens_core.ink" as core;
import "rig.ink" as r;
import "geometry_math.ink" as math;

// p89-camera-control.js. A transition captures velocity at the edit,
// while the authored shot keeps sampling even at full manual weight.
record Tuning {handoff:f64,damping:f64,limits:stage.Orbit,}
record Input {yaw:f64,pitch:f64,dolly:f64,pan:core.Pair,lens:stage.Optics,composition:Option<core.Pair>,}
record Frame {time:f64,shot:String,camera:frames.View,mode:String,weight:f64,}
record Transition {duration:f64,elapsed:f64,from:frames.View,velocity:Option<frames.Pose>,}
record State {
    tuning:Tuning,scripted:track.Sample,current:Frame,started:Bool,goal:frames.View,free:frames.View,
    transition:Transition,velocity:Option<frames.Pose>,
}
pub fn defaults()->Tuning {return Tuning{handoff:0.65f64,damping:12f64,limits:stage.unrestricted()};}
pub fn delta()->Input {
    return Input{yaw:0f64,pitch:0f64,dolly:0f64,pan:core.Pair{x:0f64,y:0f64},lens:stage.empty(),composition:None};
}
fn duration(d:f64)->Bool {return d>=0f64&&d<=60f64;}
pub fn control(initial:track.Sample,t:Tuning)->Result<State,String> {
    if !duration(t.handoff)||!(t.damping>=0f64&&t.damping<=1000f64) {return Err("invalid sampler or tuning");}
    let limits=stage.orbit(t.limits,0.41f64)?;
    let v=initial.camera;
    if !stage.valid(v)||initial.time!=0f64 {return Err("expected a camera sampled at time zero");}
    let current=Frame{time:0f64,shot:initial.shot,camera:v,mode:"rig",weight:0f64};
    let transition=Transition{duration:0f64,elapsed:0f64,from:v,velocity:None};
    return Ok(State{tuning:Tuning{..t,limits:limits},scripted:initial,current:current,started:false,goal:v,free:v,transition:transition,velocity:None});
}
fn pose(v:frames.View)->frames.Pose {return frames.Pose{target:v.target,yaw:v.yaw,pitch:v.pitch,dist:v.dist,fov:v.fov};}
fn moved(v:frames.View,p:frames.Pose)->frames.View {
    return frames.View{..v,target:p.target,yaw:p.yaw,pitch:p.pitch,dist:p.dist,fov:p.fov};
}
fn constrain(v:frames.View,t:Tuning)->frames.View {
    let safe=frames.constrain(v.pitch,v.dist);
    return stage.constrain(frames.View{..v,pitch:safe.x,dist:safe.y},t.limits);
}
fn begin(s:State,manual:Bool,d:f64)->Result<State,String> {
    if !duration(d) {return Err("handoff duration must be in [0,60]");}
    let v=s.current.camera;
    let tr=Transition{duration:d,elapsed:0f64,from:v,velocity:s.velocity};
    let at=Frame{..s.current,mode:frames.mode(manual,d),camera:if d==0f64&&!manual {s.scripted.camera} else {v},
        weight:if d>0f64 {s.current.weight} else {choose(manual,1f64,0f64)}};
    return Ok(State{..s,current:at,transition:tr,started:true,goal:choose(manual,v,s.goal),free:choose(manual,v,s.free)});
}
pub fn take(s:State,d:f64)->Result<State,String> {return begin(s,true,d);}
pub fn release(s:State,d:f64)->Result<State,String> {return begin(s,false,d);}
pub fn input(s:State,i:Input)->Result<State,String> {
    if !is_finite(i.yaw)||!is_finite(i.pitch)||!(math.abs(i.dolly)<=20f64)||!is_finite(i.pan.x)||!is_finite(i.pan.y) {
        return Err("invalid orbit, pan or dolly input");
    }
    let next:Result<State,String>=if frames.follow(s.current.mode) {Ok(s)} else {take(s,s.tuning.handoff)};
    let state=next?;
    let v=stage.apply(state.goal,i.lens,i.composition)?;
    let p=frames.edit(pose(v),i.yaw,i.pitch,i.dolly,i.pan.x,i.pan.y);
    return Ok(State{..state,goal:constrain(moved(v,p),s.tuning)});
}
fn drift(tr:Transition,t:f64)->frames.View {
    return tr.velocity.fold(fn(v)=>moved(tr.from,frames.extrapolate(pose(tr.from),v,t)),fn(u)=>tr.from);
}
fn mix(s:State,dt:f64,script:track.Sample)->Result<State,String> {
    let manual=frames.follow(s.current.mode);
    let tr=s.transition;
    var free:frames.View=s.free;
    if manual {
        let change=stage.blend(s.free,s.goal,frames.damping(s.tuning.damping,dt));
        let old=s.free;
        if change.fold(fn(v)=>false,fn(e)=>true) {return Err("invalid free camera");}
        free=constrain(change.fold(fn(v)=>v,fn(e)=>old),s.tuning);
    }
    let step=frames.advance(tr.duration,tr.elapsed,dt,manual);
    let goal=choose(manual,free,script.camera);
    let mode=if step.done {frames.mode(manual,0f64)} else {s.current.mode};
    let next:Result<frames.View,String>=if step.done {Ok(goal)} else {stage.blend(drift(tr,step.elapsed),goal,step.w)};
    let camera=next?;
    let frame=Frame{time:script.time,shot:script.shot,weight:step.weight,mode:mode,camera:camera};
    return Ok(State{..s,current:frame,scripted:script,free:free,transition:Transition{..tr,elapsed:step.elapsed}});
}
pub fn updateWith(s:State,dt:f64,script:track.Sample)->Result<State,String> {
    if !duration(dt)||!is_finite(script.time)||script.time<0f64||!stage.valid(script.camera) {return Err("invalid camera update");}
    let next=mix(s,dt,script)?;
    let prior=choose(s.started,s.current.camera,script.camera);
    let velocity:Option<frames.Pose>=if dt>0f64 {Some(frames.velocity(pose(prior),pose(next.current.camera),dt))}
        else {if script.time<s.current.time {None} else {s.velocity}};
    return Ok(State{..next,started:true,velocity:velocity});
}
pub fn update(s:State,d:track.Definition,dt:f64)->Result<State,String> {
    let scripted=track.sample(d,s.current.time+dt,"")?;
    return updateWith(s,dt,scripted);
}
