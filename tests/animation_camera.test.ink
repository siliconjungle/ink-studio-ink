module StudioAnimationCameraTests;
import "../src/animation_shake.ink" as c;
import "../src/animation_camera.ink" as waves;
import "../src/scene_camera_impulses.ink" as fx;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as r;
fn close(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-10f64;}
fn compare()->Result<Bool,String> {
    let camera=c.create()?;
    let log=[c.Pulse{time:0.3f64,amount:2f64,mode:"add"},c.Pulse{time:0.1f64,amount:4f64,mode:""},c.Pulse{time:0.3f64,amount:1f64,mode:"max"}];
    let sought=c.seek(camera,log,0.35f64)?;
    let a=c.advance(camera,0.1f64)?;
    let b=c.advance(c.impulse(a,4f64,""),0.2f64)?;
    let d=c.advance(c.impulse(c.impulse(b,2f64,"add"),1f64,"max"),0.05f64)?;
    return Ok(close(sought.amplitude,1.2967715456595086f64)&&close(sought.offset.at_or(0,0f64),1.027862947312645f64)&&
        close(sought.offset.at_or(1,0f64),-1.1401861678457406f64)&&close(d.amplitude,sought.amplitude));
}
fn test_seek()->Bool {return compare()==Ok(true);}
fn binding()->Result<Bool,String> {
    let camera=c.create()?;
    let started=c.advance(camera,2f64)?;
    let fired=c.emit(started,fx.event(1,"step",0f64,0.5f64),None)?;
    let next=c.advance(fired,0.1f64)?;
    let pose=waves.Camera{eye:r.zero(),axes:r.identity()};
    let v=c.sample(next,2.1f64,pose)?;
    let world=fx.frame(c.bind(next,fx.inputs()),pose)?;
    return Ok(v.active==["step"]&&world==Some(v));
}
fn test_effects()->Bool {return binding()==Ok(true);}
