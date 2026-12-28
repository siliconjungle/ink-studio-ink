module StudioAnimationShake;
import "animation_camera.ink" as waves;
import "animation_events.ink" as events;
import "animation_presentation.ink" as p;
import "scene_camera_impulses.ink" as fx;
import "rig.ink" as r;

record Camera {clock:f64,amplitude:f64,offset:List<f64>,rate:f64,decay:f64,channels:List<p.Oscillator>,effects:fx.Engine,}
record Pulse {time:f64,amount:f64,mode:String,}
pub fn camera(effects:fx.Engine)->Camera {
    let channels=[p.Oscillator{frequency:12.9898f64,phase:0f64},p.Oscillator{frequency:78.233f64,phase:1f64},p.Oscillator{frequency:0f64,phase:0f64}];
    return Camera{clock:0f64,amplitude:0f64,offset:[0f64,0f64,0f64],rate:50f64,decay:12f64,channels:channels,effects:effects};
}
pub fn create()->Result<Camera,String> {
    let engine=fx.create(fx.defaults(),[],[])?;
    return Ok(camera(engine));
}
pub fn impulse(c:Camera,amount:f64,mode:String)->Camera {
    return Camera{..c,amplitude:p.impulse(c.amplitude,amount,mode)};
}
pub fn emit(c:Camera,event:fx.Event,at:Option<f64>)->Result<Camera,String> {
    let time=at.fold(fn(t)=>t,fn(unit)=>c.clock);
    let next=fx.emit(c.effects,fx.Event{..event,value:waves.Impulse{..event.value,time:time}})?;
    return Ok(Camera{..c,effects:next});
}
pub fn sample(c:Camera,time:f64,pose:waves.Camera)->Result<fx.Sample,String> {
    return fx.sample(c.effects,time,pose);
}
pub fn bind(c:Camera,world:fx.Inputs)->fx.Inputs {
    return fx.Inputs{..world,world:Some(fx.Source{engine:Some(c.effects)})};
}
fn move(c:Camera,time:f64,amplitude:f64)->Result<Camera,String> {
    let pose=waves.Camera{eye:r.zero(),axes:r.identity()};
    let turn=fx.seek(c.effects,r.max(time,0f64),pose)?;
    return Ok(Camera{..c,clock:time,effects:turn.state,amplitude:amplitude,offset:p.offset(c.channels,time,c.rate,amplitude)});
}
pub fn advance(c:Camera,dt:f64)->Result<Camera,String> {
    return move(c,c.clock+dt,p.decay(c.amplitude,dt,c.decay));
}
pub fn seek(c:Camera,log:List<Pulse>,time:f64)->Result<Camera,String> {
    var last:f64=0f64;
    var amp:f64=0f64;
    for i in events.order(log.map(fn(row)=>row.time)) {
        let row=log.at_or(i,Pulse{time:0f64,amount:0f64,mode:""});
        if row.time<=time {
            amp=p.impulse(p.decay(amp,row.time-last,c.decay),row.amount,row.mode);
            last=row.time;
        }
    }
    return move(c,time,p.decay(amp,r.max(0f64,time-last),c.decay));
}
