module Studio.SceneCameraImpulsesTests;
import "../src/scene_camera_impulses.ink" as c;
import "../src/animation_camera.ink" as w;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

// camera-impulses.js, ee23e527e767bd90a47edc8a817c6774dbfd7a83.
fn near(a:f64,b:f64)->Bool {return g.abs(a-b)<1e-10f64;}
fn eye()->w.Camera {return w.Camera{eye:r.zero(),axes:r.identity()};}
fn engine()->Result<c.Engine,String> {
    let cfg=c.Settings{..c.defaults(),seed:27,translationLimit:0.2f64};
    let a=c.event(27,"splash",0.3f64,1f64);
    let b=c.event(27,"bar",0.3f64,0.7f64);
    let fall=w.Falloff{enabled:true,inner:1f64,outer:4f64,power:2f64};
    let pulse=w.Impulse{..a.value,source:r.point(0f64,0f64,-2f64),located:true,space:"impact",profile:"pulse",falloff:fall,
        translation:r.point(0.1f64,0.2f64,1f64),propagationSpeed:4f64,lever:r.point(1f64,0f64,0f64),angularGain:0.4f64};
    let shake=w.Impulse{..b.value,profile:"shake",translation:r.point(0.2f64,0f64,0f64)};
    return c.create(cfg,[c.Event{..a,value:pulse},c.Event{..b,value:shake}],[c.layer(27,"grip")]);
}
fn visible(s:c.Engine)->Result<Bool,String> {
    let input=c.Inputs{..c.inputs(),look:Some(c.Source{engine:Some(s)}),domain:Some(0.55f64),time:Some(1f64)};
    let first=c.frame(input,eye())?;
    let second=c.frame(c.Inputs{..input,impulseTime:Some(0.9f64),cameraTime:Some(0.8f64)},eye())?;
    return Ok(first.fold(fn(q)=>early(q),fn(u)=>false)&&second.fold(fn(q)=>late(q),fn(u)=>false)&&
        c.frame(c.Inputs{..input,lockCamera:true},eye())==Ok(None)&&
        c.frame(c.Inputs{..input,override:Some(c.Source{engine:None})},eye())==Ok(None));
}
fn early(q:c.Sample)->Bool {
    return q.time==0.55f64&&q.pending==["splash"]&&q.active==["bar","grip"]&&
        near(q.motion.translation.x,0.018859106776982985f64)&&near(q.motion.rotation.z,0.00018630408013186047f64);
}
fn late(q:c.Sample)->Bool {
    return q.time==0.9f64&&q.pending==[]&&q.active==["bar","splash","grip"]&&
        near(q.motion.translationScale,0.5421763823702305f64)&&near(q.motion.translation.z,0.19509595676216615f64)&&
        near(q.motion.rotation.y,-0.1442323411360127f64);
}
fn test_live_frame()->Bool {return engine().fold(fn(s)=>visible(s).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);}
fn resume(s:c.Engine)->Result<Bool,String> {
    let q=c.seek(s,0.55f64,eye())?;
    let next=c.advance(q.state,0.35f64,eye())?;
    let old=c.restore(c.clear(s),q.state.current)?;
    let replay=c.advance(old,0.35f64,eye())?;
    let stale=c.Save{..old.current,clock:w.Clock{time:0f64,compensation:0.01f64}};
    return Ok(next==replay&&near(replay.result.time,0.9f64)&&
        c.restore(s,stale).fold(fn(q)=>false,fn(e)=>true)&&c.reset(old)==Ok(s));
}
fn test_restore()->Bool {return engine().fold(fn(s)=>resume(s).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);}
