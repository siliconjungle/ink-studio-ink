module Studio.RenderCelestialTracksTests;

import "std:json" as j;
import "render_relight_fixture.ink" as a;
import "render_material_fixture.ink" as f;
import "../src/render_celestial_tracks.ink" as c;
import "../src/portauthor_document.ink" as d;
import "../src/sky_environment.ink" as sky;
import "../src/rig.ink" as r;

// ee23e527 celestial-tracks.js, using the same two-key sun as
// tests/splat-relighting.test.js. Additional probes exercise the negative
// wrap, the appended closing key and the eclipse's apparent disk area.
fn program(raw:j.Json)->c.Program {
    return c.compile(raw).fold(fn(p)=>p,fn(issue)=>c.Program{tracks:[],primarySun:""});
}
fn light(p:c.Program,time:f64)->sky.Sun {
    let invalid=sky.Sun{axis:r.zero(),tint:r.zero(),gain: -1f64};
    return c.lighting(p,time).fold(fn(q)=>q.sun.fold(fn(s)=>s,fn(unit)=>invalid),fn(error)=>invalid);
}
fn bodies(rows:List<j.Json>)->j.Json {return f.set("bodies",j.array(rows));}
fn named(id:String,rows:List<j.Json>)->j.Json {return j.object([f.text("primarySun",id),f.member("bodies",j.array(rows))]);}
fn bad(raw:j.Json)->Bool {return c.compile(raw).fold(fn(p)=>false,fn(issue)=>true);}
fn test_smooth_elevation_blends_solar_disk_coverage_at_the_horizon()->Bool {
    let p=program(a.sky());
    let bright=light(p,1f64);
    let dusk=light(p,2f64);
    return bright.gain==1f64 && f.close(bright.axis.y,0.23830966619560054f64) &&
        f.close(bright.axis.z,0.9711892210057428f64) && dusk.axis==r.identity().z && dusk.gain==0.5f64 &&
        light(p,4f64).gain==0f64;
}
fn track(mode:String)->j.Json {
    let start=j.object([f.n("at","2"),f.n("azimuth","3.1"),f.n("elevation","0"),f.n("radius","0.05"),f.text("ease","linear")]);
    let end=j.object([f.n("at","6"),f.n("azimuth","-3.1"),f.n("elevation","0.4"),f.n("opacity","0.3"),f.text("ease","hold")]);
    return j.object([f.text("id","drive"),f.text("kind","sun"),f.n("period","8"),
        f.text("azimuthMode",mode),f.member("keys",j.array([start,end]))]);
}
fn test_looping_before_zero_chooses_the_shortest_arc_unless_unwrapped()->Bool {
    let shortest=program(named("drive",[track("shortest")]));
    let long=program(named("drive",[track("unwrapped")]));
    let a0=light(shortest,-4f64);
    let b=light(long,-4f64);
    return f.close(a0.axis.y,0.19866933079506122f64) && f.close(a0.axis.z,-0.9800665778412416f64) &&
        f.close(a0.gain,0.65f64) && f.close(b.axis.z,0.9800665778412416f64) && b.gain==a0.gain;
}
fn test_a_hold_reaches_the_exact_next_key_when_the_cycle_restarts()->Bool {
    let p=program(named("drive",[track("shortest")]));
    let before=light(p,9f64);
    return before==light(p,6f64) && before.gain==0.3f64 && f.close(before.axis.x,-0.038298326272104964f64) &&
        light(p,10f64)==light(p,2f64) && light(p,10f64).gain==0.5f64;
}
fn mask(target:String)->j.Json {
    return j.object([f.text("id","near"),f.text("kind","eclipse"),f.text("target",target),
        f.n("radius","0.013"),f.member("keys",j.array([a.at("0","0.35")]))]);
}
fn test_quarter_disk_occlusion_agrees_with_the_full_painted_sky()->Bool {
    let p=program(named("main",[a.sun(),mask("main")]));
    let noon=light(p,0f64);
    let painted=c.frame(p,0f64).fold(fn(q)=>q.sun,fn(issue)=>None);
    return f.close(noon.gain,0.75f64) && painted==Some(noon) && light(p,1f64).gain==1f64;
}
fn test_gating_uses_unwrapped_seconds_and_excludes_the_exact_end()->Bool {
    let raw=d.overlay(track("shortest"),[f.n("start","3"),f.n("end","8")]);
    let p=program(named("drive",[raw]));
    return light(p, -4f64).gain==0f64 && light(p,3f64).gain>0f64 && light(p,8f64).gain==0f64;
}
fn test_unknown_sun_duplicate_ids_and_orphaned_masks_cannot_enter_a_rig()->Bool {
    return bad(named("missing",[a.sun()])) && bad(bodies([a.sun(),a.sun()])) &&
        bad(bodies([a.sun(),mask("missing")])) && bad(bodies([mask("near")])) && bad(f.set("bodies",j.boolean(true)));
}
fn test_reject_non_increasing_keys_short_period_or_unknown_interpolation()->Bool {
    let repeated=d.overlay(a.sun(),[f.member("keys",j.array([a.at("1","0.4"),a.at("1","0.9")]))]);
    return bad(bodies([repeated])) && bad(bodies([d.overlay(a.sun(),[f.n("period","2")])])) &&
        bad(bodies([track("backwards")])) && bad(bodies([d.overlay(a.sun(),[f.n("glowRadius","0")])]));
}
fn test_compiled_input_authored_fallback_and_false_override_are_distinct()->Bool {
    let raw=a.sky();
    let p=program(raw);
    let existing:Option<c.Source>=Some(c.Source.Compiled(p));
    return c.settings(existing,Some(c.Source.Document(j.boolean(true))))==Ok(Some(p)) &&
        c.settings(Some(c.Source.Document(raw)),None)==Ok(Some(p)) &&
        c.settings(existing,Some(c.Source.Document(j.boolean(false))))==Ok(None);
}
