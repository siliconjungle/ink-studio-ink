module Studio.SceneCameraControlTests;
import "../src/scene_camera_staging.ink" as stage;
import "../src/scene_camera_control.ink" as ctl;
import "../src/scene_camera_track.ink" as track;
import "../src/portlens_core.ink" as core;
import "../src/portlens_frames.ink" as frames;
import "../src/animation_timing.ink" as t;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83, camera-lens.js,
// kit/p89-camera-control.js and kit/p89-camera-rig.js.
fn near(x:f64,y:f64)->Bool {return g.abs(x-y)<1e-10f64;}
fn pair(x:f64,y:f64)->core.Pair {return core.Pair{x:x,y:y};}
fn staged()->Result<Bool,String> {
    let base=stage.Layer{..stage.layer(),optics:stage.Optics{..stage.empty(),focal:Some(40f64)}};
    let sensor=stage.Layer{..stage.layer(),optics:stage.Optics{..stage.empty(),sensor:Some(36f64)}};
    let result=stage.view(base,[sensor,stage.Layer{..stage.layer(),projection:"orthographic",dist:Some(6f64)}])?;
    let v=result.camera;
    let conflict=stage.Optics{..stage.empty(),fov:Some(1f64),focal:Some(40f64)};
    return Ok(v.incoming&&near(v.fov,0.8457078522658814f64)&&near(result.lens.focalLength,40f64)&&
        v.focusDistance==6f64&&result.lens.focusDistance==None&&
        stage.lens(base.optics,conflict).fold(fn(l)=>false,fn(e)=>true)&&
        stage.composition(pair(0f64,1f64))==Ok(pair(0f64,1f64))&&stage.composition(pair(1.01f64,0f64)).fold(fn(p)=>false,fn(e)=>true));
}
fn test_lens_layers()->Bool {return staged().fold(fn(ok)=>ok,fn(e)=>false);}
fn bounds()->Result<Bool,String> {
    let o=stage.Orbit{yaw:Some(pair(-1f64,1f64)),pitch:Some(pair(-0.4f64,0.4f64)),distance:Some(pair(0.1f64,6f64))};
    let v=frames.View{..track.shot("a").pose,yaw:r.tau()+1.6f64,pitch:1f64,incoming:true};
    let checked=stage.orbit(o,0f64)?;
    let a=stage.constrain(v,checked);
    let b=frames.View{..a,yaw:0.2f64,dist:3f64,incoming:false};
    let mid=stage.blend(a,b,0.5f64)?;
    return Ok(near(a.yaw,r.tau()+1f64)&&a.pitch==0.4f64&&a.dist==6f64&&
        near(mid.yaw,r.tau()+0.6f64)&&near(mid.dist,sqrt(18f64))&&!mid.incoming&&
        stage.blend(a,b,1f64)==Ok(b)&&stage.blend(a,b,-1f64).fold(fn(q)=>false,fn(e)=>true)&&
        stage.orbit(o,0.41f64).fold(fn(q)=>false,fn(e)=>true));
}
fn test_orbit_and_projection()->Bool {return bounds().fold(fn(ok)=>ok,fn(e)=>false);}
fn program()->Result<track.Definition,String> {
    let key=t.Key{..t.key(0f64,[0f64]),curve:"linear"};
    let row=track.Shot{..track.shot("wide"),yaw:[key,t.key(2f64,[2f64])]};
    return track.compile(track.Definition{shots:[row],sequence:[track.cut(0f64,"wide")]});
}
fn drive(d:track.Definition)->Result<ctl.State,String> {
    let limits=stage.Orbit{yaw:None,pitch:Some(pair(-0.3f64,0.3f64)),distance:Some(pair(5f64,16f64))};
    let first=track.sample(d,0f64,"")?;
    let s=ctl.control(first,ctl.Tuning{handoff:0.5f64,damping:4f64,limits:limits})?;
    let seeded=ctl.update(s,d,0f64)?;
    let live=ctl.update(seeded,d,0.1f64)?;
    let edit=ctl.Input{..ctl.delta(),yaw:0.5f64,pitch:0.8f64,dolly:1f64,pan:pair(1f64,2f64),
        lens:stage.Optics{..stage.empty(),sensor:Some(36f64)}};
    let taken=ctl.input(live,edit)?;
    return ctl.update(taken,d,0.25f64);
}
fn transition()->Result<Bool,String> {
    let d=program()?;
    let hand=drive(d)?;
    let manual=ctl.update(hand,d,0.25f64)?;
    let released=ctl.release(manual,0.5f64)?;
    let back=ctl.update(released,d,0.25f64)?;
    let done=ctl.update(back,d,0.25f64)?;
    return Ok(verify(hand,manual,back,done));
}
fn verify(hand:ctl.State,manual:ctl.State,back:ctl.State,done:ctl.State)->Bool {
    return hand.current.mode=="toFree"&&hand.current.weight==0.5f64&&near(hand.current.camera.yaw,0.3830301397071394f64)&&
        near(hand.current.camera.target.z,-0.03155337756027862f64)&&manual.current.mode=="free"&&
        near(manual.current.camera.dist,15.389034148239796f64)&&near(manual.current.camera.fov,0.9094777703915413f64)&&
        back.current.mode=="toRig"&&near(back.current.camera.yaw,0.765817288528124f64)&&
        done.current.mode=="rig"&&near(done.current.camera.yaw,1.1f64)&&done.current.weight==0f64;
}
fn test_free_to_authored()->Bool {return transition().fold(fn(ok)=>ok,fn(e)=>false);}
