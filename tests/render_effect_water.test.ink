module Studio.RenderEffectWaterTests;

import "../src/render_ripple.ink" as water;
import "../src/render_ring_sampler.ink" as drops;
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

// ee23e527 KIT.splatEffects.surfaceSource on the original rim row 1119.
// Bind the empty field before adding the drop, then remove it again.
fn paint()->j.Json {
    return j.object([a.text("type","reflection"),a.text("source","scene"),a.text("sky","#e9fd31"),
        a.text("horizon","#313144"),a.text("ground","#65ad4b"),a.n("strength","0.84"),
        a.n("f0","0.25"),a.n("power","2.75")]);
}
fn authored()->j.Json {
    let d=j.object([a.member("at",a.rgb("-0.2","0","0.5")),a.n("start","0.2"),a.n("strength","1.23")]);
    return j.object([a.text("type","rings"),a.n("amplitude","0.55"),a.n("scale","0.38"),a.n("width","0.95"),
        a.member("drops",j.array([d]))]);
}
fn site()->world.World {
    return world.World{..world.world(sphere.points()),surfaceData:sphere.normal()};
}
fn prepare(normal:j.Json,threshold:f64)->Result<live.Program,String> {
    let layers=a.set("surface",paint());
    let settings=j.object([a.text("name","rim"),a.member("normal",normal),a.member("layers",layers)]);
    let options=source.Options{..sphere.options(),minLuma:threshold,attempts:1};
    return live.prepare(site(),light.scene([light.binding(settings)]),options,reg.empty());
}
fn touch()->drops.Drop {
    return drops.Drop{..drops.drop(r.point(-0.2f64,0f64,0.5f64)),start:0.2f64,strength:1.23f64};
}
fn pool()->Result<water.Field,String> {
    return water.field(water.Settings{..water.defaults(),scale:0.38f64,width:Some(0.95f64),amplitude:0.55f64});
}
fn draw(p:live.Program,t:f64)->Result<fx.Sample,String> {
    let q=fx.Request{scene:site(),birth:t,serial:0f64,random:b.Dice{seed:13,index:0}};
    return live.select(p,reg.empty(),q);
}
fn accepted(p:live.Program,t:f64,expected:r.Point,luma:f64)->Bool {
    let hit=draw(p,t).fold(fn(s)=>s.hit,fn(e)=>None);
    return hit.fold(fn(h)=>same(h,expected,luma),fn(e)=>false);
}
fn same(h:fx.Hit,expected:r.Point,luma:f64)->Bool {
    let n=world.triple(sphere.normal(),1);
    let actual=h.rgb.fold(fn(c)=>c,fn(e)=>r.zero());
    return h.normal==Some(n) && a.close(h.luma,luma) && g.len(r.sub(actual,expected))<1e-10f64;
}
fn unchanged(p:live.Program,t:f64)->Bool {
    let rgb=r.point(0.1601093762386207f64,0.16568201471928334f64,0.1854448659618533f64);
    return accepted(p,t,rgb,0.16697465086147006f64);
}
fn changed(p:live.Program)->Bool {
    let rgb=r.point(0.15455216417715092f64,0.16637636842661513f64,0.16322226503593198f64);
    return accepted(p,0.64f64,rgb,0.1623559916431734f64);
}
fn attached()->Result<Bool,String> {
    let p=prepare(j.boolean(false),0f64)?;
    let f=pool()?;
    let before=live.withRings(p,1,f.normal)?;
    let entered=water.add(f,touch())?;
    let wet=live.withRings(before,1,entered.normal)?;
    let cleared=water.remove(entered,entered.serial);
    let after=live.withRings(wet,1,cleared.field.normal)?;
    return Ok(unchanged(before,0.64f64) && changed(wet) && unchanged(after,0.64f64));
}
fn test_an_added_and_removed_source_changes_reflected_light_without_moving_the_emitter()->Bool {
    return attached().fold(fn(valid)=>valid,fn(e)=>false);
}
fn test_stored_rings_give_the_same_reflected_rim_as_the_live_field()->Bool {
    return prepare(authored(),0f64).fold(fn(p)=>changed(p),fn(e)=>false);
}
fn test_source_is_invisible_at_birth_and_after_the_front_has_passed()->Bool {
    return prepare(authored(),0f64).fold(fn(p)=>unchanged(p,0.2f64) && unchanged(p,1.6f64),fn(e)=>false);
}
fn crosses()->Result<Bool,String> {
    let p=prepare(authored(),0.17f64)?;
    let early=draw(p,0.29f64)?;
    let late=draw(p,0.64f64)?;
    let rgb=r.point(0.17382748499804143f64,0.17534674382267731f64,0.2227806998609592f64);
    return Ok(early.hit==None && accepted(p,0.41f64,rgb,0.18200605958102883f64) && late.hit==None);
}
fn test_the_reflected_light_controls_luma_eligibility_at_birth_time()->Bool {
    return crosses().fold(fn(valid)=>valid,fn(e)=>false);
}
fn invalid()->Result<Bool,String> {
    let p=prepare(authored(),0f64)?;
    let f=pool()?;
    let zero=live.withRings(p,0,f.normal).fold(fn(q)=>false,fn(e)=>true);
    let b0=live.withRings(p,2,f.normal).fold(fn(q)=>false,fn(e)=>true);
    return Ok(zero && b0);
}
fn test_invalid_material_slots_do_not_take_a_field()->Bool {
    return invalid().fold(fn(valid)=>valid,fn(e)=>false);
}
