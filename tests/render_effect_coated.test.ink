module Studio.RenderEffectCoatedTests;

import "../src/render_material.ink" as material;
import "../src/render_effect_live.ink" as live;
import "../src/render_effect_lighting.ink" as light;
import "../src/render_effect_registry.ink" as reg;
import "../src/render_effect_surface.ink" as source;
import "../src/render_effect_emitter.ink" as fx;
import "../src/render_effect_births.ink" as b;
import "../src/splats_frames.ink" as world;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;
import "render_lit_sphere.ink" as sphere;
import "render_material_fixture.ink" as a;
import "std:json" as j;

// ee23e527. Take the measured sphere's rim, select indices:[1119] and
// replace its baked setting with KIT.material.resolve(...).surface.
// KIT.splatEffects.surfaceSource reads geometry, visibility, sun, camera
// and all four layers. Here that exact row is the only row in the world.
fn settings(surface:j.Json,controls:j.Json)->Result<light.Scene,String> {
    let raw=j.object([a.text("albedo","#9a4123"),a.member("surface",surface),a.member("controls",controls)]);
    let actual=material.resolve(raw,material.options())?;
    let binding=light.binding(a.at(actual,"surface"));
    let sun=r.point(-0.4783648732349398f64,0.7653837971759038f64,0.4305283859114458f64);
    return Ok(light.scene([light.Binding{..binding,sun:sun}]));
}
fn normalPaint()->j.Json {return a.set("name",j.text("rim"));}
fn front()->r.Point {return r.point(0f64,0f64,4f64);}
fn select(surface:j.Json,controls:j.Json,eye:r.Point,threshold:f64)->Result<fx.Sample,String> {
    let scene=settings(surface,controls)?;
    let w=world.World{..world.world(sphere.points()),surfaceData:sphere.normal()};
    let options=source.Options{..sphere.options(),eye:Some(eye),grazing:1f64,attempts:1,minLuma:threshold};
    let p=live.prepare(w,scene,options,reg.empty())?;
    let q=fx.Request{scene:w,birth:0f64,serial:0f64,random:b.Dice{seed:13,index:0}};
    return live.select(p,reg.empty(),q);
}
fn same(hit:fx.Hit,rgb:r.Point,luma:f64)->Bool {
    return hit.index==0 && a.close(hit.luma,luma) && hit.rgb.fold(fn(c)=>g.len(r.sub(c,rgb))<1e-10f64,fn(e)=>false);
}
fn picked(surface:j.Json,eye:r.Point,rgb:r.Point,luma:f64)->Bool {
    let result=select(surface,a.sample(),eye,0f64);
    return result.fold(fn(p)=>p.random.index==1 && p.hit.fold(fn(h)=>same(h,rgb,luma),fn(e)=>false),fn(e)=>false);
}
fn test_live_emitter_inherits_the_metal_and_dielectric_stack()->Bool {
    let rgb=r.point(0.22855481897943963f64,0.19672048280981808f64,0.191114243687274f64);
    return picked(normalPaint(),front(),rgb,0.20542984779232293f64);
}
fn test_live_view_direction_changes_the_horizon_and_sky_mixture()->Bool {
    let rgb=r.point(0.14668266921690712f64,0.11978141959358382f64,0.11624056341827455f64);
    return picked(normalPaint(),r.point(-2f64,2f64,2f64),rgb,0.1273206660542844f64);
}
fn test_negative_elevation_reveals_a_different_reflected_environment()->Bool {
    let rgb=r.point(0.2711484266741898f64,0.24455169105113472f64,0.25977494046169636f64);
    return picked(normalPaint(),r.point(0f64,-6f64,0f64),rgb,0.2548141991496355f64);
}
fn test_authored_suppression_removes_only_the_reflection_from_selection()->Bool {
    let layers=a.set("control-reflection",j.boolean(false));
    let surface=j.object([a.text("name","rim"),a.member("layers",layers)]);
    let v=0.08533333333333333f64;
    return picked(surface,front(),r.point(v,v,v),v);
}
fn test_post_shading_luminance_gate_rejects_without_extra_random_draws()->Bool {
    let result=select(normalPaint(),a.sample(),front(),0.20543f64);
    return result.fold(fn(p)=>p.hit==None && p.random.index==1,fn(e)=>false);
}
