module Studio.RenderRelightFrame;

import "std:json" as j;
import "render_shadow_art.ink" as art;
import "render_relight_settings.ink" as lamp;
import "render_celestial_tracks.ink" as tracks;
import "lighting_targets.ink" as light;
import "sky_environment.ink" as sky;
import "sky_schedule.ink" as clock;

// splat-relighting.js frame(). Scene animation time and the sky clock
// are independent. The clock program already carries its profile pins.
record Source {relighting:Option<j.Json>,celestialTracks:Option<tracks.Source>,}
record Timeline {skyTime:f64,clock:Option<clock.Program>,}
record Plan {settings:lamp.Settings,celestial:Option<tracks.Program>,}
record Rig {
    ambient:f64,referenceAmbient:f64,strength:f64,sun:Option<lamp.Sun>,reference:Option<lamp.Sun>,
    select:Option<art.Rule>,lamps:List<lamp.Lamp>,
}
pub fn source(raw:Option<j.Json>)->Source {return Source{relighting:raw,celestialTracks:None};}
pub fn timeline(time:f64)->Timeline {return Timeline{skyTime:time,clock:None};}
fn compilePlan(q:lamp.Settings,authored:Source,override:Source)->Result<Option<Plan>,String> {
    if q.strength==0f64 {return Ok(None);}
    if q.sun!=lamp.Source.Environment && q.referenceSun!=lamp.Source.Environment {
        return Ok(Some(Plan{settings:q,celestial:None}));
    }
    let compiled=tracks.settings(authored.celestialTracks,override.celestialTracks)?;
    return Ok(Some(Plan{settings:q,celestial:compiled}));
}
pub fn prepare(authored:Source,override:Source)->Result<Option<Plan>,String> {
    let config=lamp.settings(authored.relighting,override.relighting)?;
    return config.fold(fn(q)=>compilePlan(q,authored,override),fn(unit)=>Ok(None));
}
fn weather(schedule:clock.Program,seconds:f64)->lamp.Sun {
    let values=clock.sample(schedule,seconds);
    let daylight=clock.scalar(values,"daylight",1f64);
    let dome=sky.frame(clock.resolved(values),sky.backdrop());
    return lamp.Sun{direction:dome.sun,color:dome.sunColor,intensity:light.strength(daylight,dome.sunStrength)};
}
fn celestial(a:sky.Sun)->lamp.Sun {return lamp.Sun{direction:a.axis,color:a.tint,intensity:a.gain};}
fn environment(config:Plan,program:Option<clock.Program>,seconds:f64)->Result<Option<lamp.Sun>,String> {
    let fallback=sky.Celestial{replacesSun:false,sun:None,layers:[]};
    let q=config.celestial.fold(fn(p)=>tracks.lighting(p,seconds),fn(unit)=>Ok(fallback))?;
    if q.replacesSun || q.sun!=None {return Ok(q.sun.fold(fn(a)=>Some(celestial(a)),fn(unit)=>None));}
    return Ok(program.fold(fn(sourceClock)=>Some(weather(sourceClock,seconds)),fn(unit)=>None));
}
fn resolve(s:lamp.Source,p:Plan,skyClock:Option<clock.Program>,seconds:f64)->Result<Option<lamp.Sun>,String> {
    return match s {
        // Explicit false has no direct component. The original row
        // loop would index false.color when a lamp or ambient changed.
        // Keep those independent contributions available here.
        lamp.Source.Disabled=>Ok(None),
        lamp.Source.Environment=>environment(p,skyClock,seconds),
        lamp.Source.Directional(a)=>Ok(Some(a)),
    };
}
fn dark(a:Option<lamp.Sun>)->Bool {return a.fold(fn(s)=>s.intensity==0f64,fn(unit)=>true);}
fn sample(p:Plan,t:Timeline)->Result<Option<Rig>,String> {
    let config=p.settings;
    let sun=resolve(config.sun,p,t.clock,t.skyTime)?;
    let reference=resolve(config.referenceSun,p,t.clock,config.referenceTime)?;
    let same=sun==reference || (dark(sun) && dark(reference));
    if same && !light.changed(config.ambient,config.referenceAmbient,f64_from_u32(length(config.lamps))) {
        return Ok(None);
    }
    return Ok(Some(Rig{ambient:config.ambient,referenceAmbient:config.referenceAmbient,strength:config.strength,
        sun:sun,reference:reference,select:config.select,lamps:config.lamps}));
}
// KIT.splatRelighting.frame
pub fn frame(plan:Option<Plan>,t:Timeline)->Result<Option<Rig>,String> {
    return plan.fold(fn(p)=>sample(p,t),fn(unit)=>Ok(None));
}
pub fn configure(authored:Source,override:Source,t:Timeline)->Result<Option<Rig>,String> {
    let prepared=prepare(authored,override)?;
    return frame(prepared,t);
}
