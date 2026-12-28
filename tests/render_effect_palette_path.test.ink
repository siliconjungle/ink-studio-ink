module Studio.RenderEffectPalettePathTests;

import "std:json" as j;
import "../src/rig.ink" as r;
import "../src/render_effect_lighting.ink" as light;
import "../src/render_effect_live.ink" as live;
import "../src/render_effect_projection.ink" as projected;
import "../src/render_effect_registry.ink" as reg;
import "../src/render_effect_surface.ink" as source;
import "../src/splats_effects.ink" as fx;
import "render_indexed_fixture.ink" as slots;
import "render_projection_fixture.ink" as art;
import "render_emitter_fixture.ink" as site;

fn settings(raw:List<j.Member>)->light.Scene {
    let layers=j.object([art.member("paint",j.object(raw))]);
    return light.scene([light.binding(j.object([art.member("layers",layers)]))]);
}
fn exposure(config:light.Scene,c:reg.Registry,point:r.Point,t:f64,base:r.Point)->Result<live.Capture,String> {
    let o=source.Options{..source.defaults(),lit:true};
    let p=live.prepare(site.geometry(),config,o,c)?;
    let h=art.incident(point.x,t);
    let s=fx.Surface{..h.sample,rgb:base,position:point};
    return live.capture(p,source.Incident{..h,local:point,sample:s},c);
}
// tests/projected-effects.test.js, forward and reverse groups. Only slot
// coordinates change. All four projected pixels start on the same gray.
fn indexed(x:f64,t:f64)->Result<live.Output,String> {
    let cycles=j.object([slots.primary("primary","3"),slots.reverse()]);
    let rows=settings([art.label("type","projected"),art.label("pattern","indexed"),
        art.member("raster",slots.raster("0")),art.member("cycles",cycles)]);
    let p=slots.palette();
    let scene=light.Scene{..rows,palette:p.colors,roles:j.object(p.roles)};
    let f=exposure(scene,reg.empty(),r.point(x,0f64,0.5f64),t,r.point(0.25f64,0.25f64,0.25f64))?;
    return live.paint(f);
}
fn rgb(x:f64,t:f64)->r.Point {
    return indexed(x,t).fold(fn(a)=>a.rgb,fn(e)=>r.point(-1f64,0f64,0f64));
}
fn test_indexed_field_steps_from_red_to_green_and_keeps_fixed_red_distinct()->Bool {
    return rgb(0.5f64,0.99f64)==r.point(1f64,0f64,0f64) && rgb(0.5f64,1f64)==r.point(0f64,1f64,0f64) &&
        rgb(2.5f64,1f64)==r.point(1f64,0f64,0f64);
}
fn test_indexed_zero_slot_overwrites_gray_and_the_null_slot_preserves_it()->Bool {
    return rgb(3.5f64,1f64)==r.zero() && rgb(4.5f64,1f64)==r.point(0.25f64,0.25f64,0.25f64);
}
// tests/field-bands.test.js. The sampler callback uses x + t on the
// supplied field. The stage returns the inside edge last in its palette.
fn answer(q:live.Question,s:live.Cursor)->Result<live.Cursor,String> {
    let i=live.event(q,q.site.field.requests.map(fn(k)=>art.read(k)))?;
    return live.respond(s,q,i,projected.unbound(i));
}
fn bands(x:f64,t:f64)->Result<live.Output,String> {
    let c=art.supplied()?;
    let f=exposure(settings(art.stepped()),c,r.point(x,0f64,0f64),t,r.point(0.2f64,0.3f64,0.4f64))?;
    let q=live.drive(f,live.start(f))?;
    let end:Result<live.Cursor,String>=match q.pending {
        Some(job)=>answer(job,q.state),
        None=>Err("Expected an external field lookup"),
    };
    let state=end?;
    return live.finish(f,state);
}
fn field(x:f64)->r.Point {
    return bands(x,0f64).fold(fn(c)=>c.rgb,fn(e)=>r.zero());
}
fn test_a_field_below_the_first_band_passes_the_base_through_then_the_edge_is_white()->Bool {
    return field(0.099f64)==r.point(0.2f64,0.3f64,0.4f64) && field(0.1f64)==r.point(1f64,1f64,1f64) &&
        field(0.14f64)==r.point(1f64,0f64,0f64);
}
fn test_field_palette_includes_the_inside_edge_after_the_color_bands()->Bool {
    let palette=bands(0.2f64,0f64).fold(fn(c)=>c.palette,fn(e)=>[]);
    return palette==[r.point(1f64,0f64,0f64),r.point(0f64,1f64,0f64),r.point(0f64,0f64,1f64),r.point(1f64,1f64,1f64)];
}
fn test_moving_through_the_field_matches_seeking_its_time()->Bool {
    let moved=bands(0.5f64,0.19f64);
    return moved.fold(fn(c)=>c.rgb==r.point(0f64,0f64,1f64),fn(e)=>false) && moved==bands(0.69f64,0f64);
}
