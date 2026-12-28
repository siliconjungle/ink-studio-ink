module Studio.RenderEffectProjectionTests;

import "std:json" as j;
import "../src/render_effect_registry.ink" as reg;
import "../src/render_effect_projection.ink" as layer;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;
import "render_projection_fixture.ink" as art;

fn input(u:f64,t:f64)->layer.Sample {
    return layer.Sample{incident:art.incident(u,t),footprint:0f64,base:r.zero()};
}
fn close(a:f64,b:f64)->Bool {return g.abs(a-b)<1e-12f64;}
fn result(px:layer.Pixel,x:f64,y:f64,w:f64)->Bool {
    return close(px.rgb.x,x) && close(px.rgb.y,y) && px.rgb.z==0.15f64 && close(px.amount,w) &&
        close(px.coverage,w) && close(px.glint,w);
}
// ee23e527 SurfaceLook.prepare + shade via KIT.splatEffects.context.
// The brush returns [x,y,time,1.5,coverage,0] to expose warp ordering,
// clamping before the mask, and ink taken from the effective weight.
fn brush(space:String)->Result<layer.Pixel,String> {
    let c=art.strokes()?;
    let p=layer.prepare(art.brush(space),art.palette(),c)?;
    let f=reg.capture(c,["ink"],0.15f64)?;
    let s=input(0.1f64,0.15f64);
    let site=layer.request(p,s,f)?;
    let i=layer.event(p,s,site,site.field.requests.map(fn(q)=>art.read(q)))?;
    return layer.resolve(p,i,art.painted(i));
}
fn test_registered_brush_receives_rest_field_scroll_and_distortion_in_order()->Bool {
    return brush("rest").fold(fn(q)=>result(q,0.2f64,1.05f64,0.15625f64),fn(e)=>false);
}
fn test_world_projection_probes_the_transformed_point_before_scroll()->Bool {
    return brush("world").fold(fn(q)=>result(q,0.59f64,7.09f64,0.352f64),fn(e)=>false);
}

fn invalid(m:List<j.Member>)->Bool {
    let c=art.supplied().fold(fn(q)=>q,fn(e)=>reg.empty());
    return layer.prepare(m,art.palette(),c).fold(fn(q)=>false,fn(e)=>true);
}
fn test_unbound_channels_invalid_axes_and_collapsed_ranges_fail_at_prepare()->Bool {
    return invalid([art.label("field","ink"),art.label("maskChannel","missing")]) &&
        invalid([art.label("pattern","contour")]) && invalid([art.number("scale","0")]) &&
        invalid([art.member("range",art.pair("0.2","0.2"))]) && invalid([art.label("space","screen")]);
}
fn emptyShader(i:layer.Event)->Result<layer.Pixel,String> {
    return Ok(layer.Pixel{..i.initial,glint:f64_from_bits(9218868437227405312)});
}
fn draw(t:f64)->Result<layer.Pixel,String> {
    let c=art.registry()?;
    let p=layer.prepare(art.fade(),art.palette(),c)?;
    let f=reg.capture(c,[],t)?;
    let s=input(0.5f64,0f64);
    let q=layer.request(p,s,f)?;
    let i=layer.event(p,s,q,[])?;
    return layer.resolve(p,i,emptyShader(i));
}
fn test_stale_frames_and_nonfinite_shader_outputs_do_not_reach_a_draw()->Bool {
    return draw(0f64).fold(fn(q)=>false,fn(e)=>e=="Projected shader output must be finite") &&
        draw(1f64).fold(fn(q)=>false,fn(e)=>e=="Projected sample and capture must use the same time");
}
