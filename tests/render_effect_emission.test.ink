module Studio.RenderEffectEmissionTests;

import "std:json" as j;
import "../src/render_effect_live.ink" as live;
import "../src/render_effect_lighting.ink" as light;
import "../src/render_effect_surface.ink" as source;
import "../src/render_effect_registry.ink" as registry;
import "../src/render_frame_splats.ink" as frames;
import "../src/pixel_values.ink" as values;
import "render_projection_fixture.ink" as art;
import "render_frame_fixture.ink" as fixture;
import "render_lit_sphere.ink" as sphere;

// ee23e527 KIT.splatEffects.surfaceSource, indices:[1119], material:"rim",
// lit:true with the projected-effects.test.js:50 raster wrapped at 2fps.
// Select the measured grazing sample, then emit with seed 13. At .65 the
// births at 0, .25 and .5 are red, red and green. Compare all 12 used f32
// words of each live splat via the same digest as the solid emitter test.
record Stage {program:live.Program,scene:sphere.Bound,}
fn settings()->light.Scene {
    let raw=j.object(values.fields(art.rgba("255")).concat([art.member("wrap",j.boolean(true))]));
    let layer=j.object([art.label("type","projected"),art.label("pattern","raster"),
        art.member("ink",j.boolean(true)),art.member("raster",raw)]);
    let layers=j.object([art.member("over",layer)]);
    let surface=j.object([art.label("name","rim"),art.member("layers",layers)]);
    return light.scene([light.binding(surface)]);
}
fn ready()->Result<Stage,String> {
    let e=sphere.bind()?;
    let o=source.Options{..sphere.options(),minLuma:0f64,attempts:2};
    let p=live.prepare(e.frame.stage.scene,settings(),o,registry.empty())?;
    return Ok(Stage{program:p,scene:e});
}
fn draw(a:Stage,f:frames.Frame,alpha:f32,t:f64)->Result<frames.Frame,String> {
    let scene=sphere.visibility(f,alpha);
    return live.emit(a.program,registry.empty(),a.scene.system,scene,0.04f64,t);
}
fn playing(a:Stage)->Result<Bool,String> {
    let first=draw(a,a.scene.frame,3.0,0.65f64)?;
    let d=first.stage.scene.data;
    return Ok(fixture.rows(first,a.scene.system.span,3,1935263593) &&
        d.at_or(23,0.0)==255.0 && d.at_or(39,0.0)==255.0 && d.at_or(55,0.0)==2293504.0);
}
fn test_each_birth_inherits_the_raster_color_at_its_own_time()->Bool {
    return ready().fold(fn(a)=>playing(a).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);
}
fn seeking(a:Stage)->Result<Bool,String> {
    let first=draw(a,a.scene.frame,3.0,0.65f64)?;
    let empty=draw(a,first,0.0,0.65f64)?;
    let earlier=draw(a,empty,3.0,0.4f64)?;
    let replay=draw(a,earlier,3.0,0.65f64)?;
    let span=a.scene.system.span;
    return Ok(fixture.rows(empty,span,0,2166136261) && fixture.rows(earlier,span,2,473313570) &&
        fixture.rows(replay,span,3,1935263593) && replay.stage.scene.data==first.stage.scene.data);
}
fn test_occlusion_rewind_and_replay_reconstruct_every_emitted_word()->Bool {
    return ready().fold(fn(a)=>seeking(a).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);
}
