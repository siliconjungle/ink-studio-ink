module Studio.RenderRelightFrameTests;

import "std:json" as j;
import "render_material_fixture.ink" as f;
import "render_relight_fixture.ink" as a;
import "../src/render_relight_frame.ink" as light;
import "../src/render_relight_settings.ink" as lamp;
import "../src/render_celestial_tracks.ink" as tracks;
import "../src/sky_schedule.ink" as clock;
import "../src/rig.ink" as r;

// Pinned sky-environment.compile then splat-relighting.frame. Sampling
// at two seconds is halfway through a two-second overcast transition.
fn weather()->Option<clock.Program> {
    let first=[clock.number("daylight",0.85f64),clock.number("overcast",0.2f64),clock.number("sunAzimuth",0f64),
        clock.number("sunAltitude",0.4f64),clock.paint("sunColor",0xccffaa),clock.number("sunStrength",2f64)];
    let last=[clock.number("daylight",0.25f64),clock.number("overcast",0.8f64),clock.number("sunAzimuth",1.2f64),
        clock.number("sunAltitude",0.1f64),clock.paint("sunColor",0x3311ff)];
    let event=clock.Event{at:1f64,duration:2f64,ease:"linear",profile:"storm"};
    let scene=clock.Source{defaults:first,profiles:[clock.Profile{id:"storm",values:last}],sequences:[],tracks:[],events:[event]};
    return clock.compile(scene,[]).fold(fn(p)=>Some(p),fn(issue)=>None);
}
fn fixed()->light.Source {return light.source(Some(j.boolean(true)));}
fn sky(raw:j.Json)->light.Source {
    return light.Source{..fixed(),celestialTracks:Some(tracks.Source.Document(raw))};
}
fn current(base:light.Source,change:light.Source,time:f64)->Option<light.Rig> {
    let now=light.Timeline{skyTime:time,clock:weather()};
    return light.configure(base,change,now).fold(fn(x)=>x,fn(issue)=>None);
}
fn missing()->lamp.Sun {return lamp.Sun{direction:r.zero(),color:r.zero(),intensity: -1f64};}
fn observed(state:Option<light.Rig>,reference:Bool)->lamp.Sun {
    let sample=state.fold(fn(q)=>if reference {q.reference} else {q.sun},fn(unit)=>None);
    return sample.fold(fn(q)=>q,fn(unit)=>missing());
}
fn test_overcast_changes_intensity_direction_and_linear_light_color_at_the_live_sky_time()->Bool {
    let now=current(fixed(),fixed(),2f64);
    let sun=observed(now,false);
    return f.close(sun.intensity,0.55f64) && f.close(sun.direction.x,0.5470891062978721f64) &&
        f.close(sun.direction.y,0.24740395925452294f64) && f.close(sun.direction.z,0.7996779293661804f64) &&
        f.close(sun.color.x,0.5999308329561137f64) && f.close(sun.color.y,0.7371999158460739f64) &&
        f.close(sun.color.z,0.8548408512699291f64) && f.close(observed(now,true).intensity,1.36f64);
}
fn test_reference_time_is_sampled_separately_from_the_clock_and_skips_identical_suns()->Bool {
    let base=light.source(Some(f.num("referenceTime","2")));
    let currentTime=current(base,fixed(),3f64);
    return f.close(observed(currentTime,true).intensity,0.55f64) &&
        f.close(observed(currentTime,false).intensity,0.1f64) && current(base,fixed(),2f64)==None;
}
fn test_a_primary_track_replaces_the_scheduled_colors_even_at_night()->Bool {
    let scene=sky(a.sky());
    let effect=current(scene,fixed(),4f64);
    let sun=observed(effect,false);
    return sun.intensity==0f64 && observed(effect,true).intensity==1f64 && sun.color==lamp.white() &&
        f.close(sun.direction.y,-0.34289780745545134f64) && current(scene,fixed(),0f64)==None;
}
fn test_sun_tracks_without_a_primary_suppress_the_clock_until_overridden()->Bool {
    let scene=sky(f.set("bodies",j.array([a.sun()])));
    let off=light.Source{..fixed(),celestialTracks:Some(tracks.Source.Document(j.boolean(false)))};
    let recovered=current(scene,off,2f64);
    return current(scene,fixed(),2f64)==None && f.close(observed(recovered,false).intensity,0.55f64);
}
fn test_zero_strength_and_explicit_suns_do_not_parse_unused_celestial_data()->Bool {
    let invalid=sky(f.num("bodies","1"));
    let disabled=light.Source{..invalid,relighting:Some(f.set("sun",j.boolean(false)))};
    let zero=light.source(Some(f.num("strength","0")));
    return light.prepare(invalid,zero)==Ok(None) && light.configure(disabled,fixed(),light.timeline(0f64))==Ok(None) &&
        light.prepare(invalid,fixed()).fold(fn(plan)=>false,fn(issue)=>true);
}
fn test_point_lamps_are_retained_with_an_unchanged_reference_and_elided_after_removal()->Bool {
    let source=light.source(Some(a.rig()));
    let removed=light.source(Some(a.lights(j.null())));
    let active=light.configure(source,fixed(),light.timeline(0f64));
    return active.fold(fn(value)=>value.fold(fn(q)=>q.lamps,fn(unit)=>[]),fn(issue)=>[])==[a.point(-0.85f64)] &&
        light.configure(source,removed,light.timeline(0f64))==Ok(None);
}
