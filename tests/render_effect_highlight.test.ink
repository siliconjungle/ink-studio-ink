module Studio.RenderEffectHighlightTests;

import "std:json" as j;
import "../src/rig.ink" as r;
import "../src/splats_effects.ink" as fx;
import "../src/geometry_domain.ink" as domain;
import "../src/render_effect_field.ink" as field;
import "../src/render_effect_context.ink" as bank;
import "../src/render_effect_registry.ink" as reg;
import "../src/render_effect_lighting.ink" as light;
import "../src/render_effect_live.ink" as live;
import "../src/render_effect_surface.ink" as source;
import "render_emitter_fixture.ink" as site;
import "render_projection_fixture.ink" as art;

// tests/projected-effects.test.js:160. The same stamp moves the stripe
// away from the center while enabling the specular finish over it.
fn water()->Result<reg.Registry,String> {
    let grid=domain.Grid{width:10,height:10,ox: -0.5f64,oz: -0.5f64,dx:0.1f64,dz:0.1f64};
    let u=field.Channel{name:"u",decay:0f64,sum:true};
    let v=field.Channel{..u,name:"v"};
    let start=field.field(grid,[],[field.channel("gate"),u,v])?;
    let brush=field.brush([field.value("u",0f64),field.value("v",0.21f64),field.value("gate",1.2f64)]);
    let f=field.stamp(start,field.event(0f64,0f64,1f64,field.Brush{..brush,radius:5f64}))?;
    let c=bank.context([bank.paint("water",f)],None)?;
    return reg.context(c,[]);
}
fn material(ch:String,sun:r.Point)->light.Scene {
    let shifts=j.array([j.text("u"),j.text("v")]);
    let stripes=[art.label("type","projected"),art.label("field","water"),art.member("warpChannels",shifts),
        art.label("pattern","stripes"),art.number("width","0.1"),art.label("color","#00ff00")];
    let mask=j.object([art.label("type","field"),art.label("field","water"),art.label("channel",ch)]);
    let gloss=[art.label("type","specular"),art.label("color","#ffffff"),art.number("roughness","0.1"),
        art.member("shadow",j.boolean(false)),art.member("mask",mask)];
    let full=light.binding(art.layers(stripes,gloss));
    return light.scene([light.Binding{..full,sun:sun}]);
}
fn ready(c:reg.Registry,ch:String,sun:r.Point)->Result<live.Program,String> {
    let o=source.Options{..source.defaults(),lit:true};
    return live.prepare(site.geometry(),material(ch,sun),o,c);
}
fn exposed(t:f64,sun:r.Point)->Result<live.Capture,String> {
    let c=water()?;
    let p=ready(c,"gate",sun)?;
    let h=art.incident(0f64,t);
    let sample=fx.Surface{..h.sample,position:r.zero()};
    return live.capture(p,source.Incident{..h,local:r.zero(),sample:sample},c);
}
fn shade(t:f64,sun:r.Point)->Result<r.Point,String> {
    let f=exposed(t,sun)?;
    let hit=live.paint(f)?;
    return Ok(hit.rgb);
}
fn color(t:f64,sun:r.Point)->r.Point {
    return shade(t,sun).fold(fn(c)=>c,fn(e)=>r.point(-1f64,0f64,0f64));
}
fn test_the_center_is_green_before_the_field_stamp()->Bool {
    return color(0f64,r.identity().y)==r.point(0f64,1f64,0f64);
}
fn test_the_same_stamp_reveals_the_specular_finish_when_the_sun_faces_the_viewer()->Bool {
    return color(1.1f64,r.identity().y)==r.point(1f64,1f64,1f64);
}
fn test_side_light_exposes_the_warped_off_stripe_under_the_finish()->Bool {
    return color(1.1f64,r.identity().x)==r.zero();
}
fn test_the_mask_and_warp_reuse_one_field_snapshot()->Bool {
    let f=exposed(1.1f64,r.identity().y);
    return f.fold(fn(q)=>q.field.reads==3 && q.field.updates==1 && length(q.field.sheets)==1,fn(e)=>false);
}
fn bad()->Result<live.Program,String> {
    let c=water()?;
    return ready(c,"missing",r.identity().y);
}
fn test_missing_mask_channel_is_rejected_when_preparing_the_material()->Bool {
    return bad().fold(fn(p)=>false,fn(e)=>e=="Unknown surface mask field or channel");
}
