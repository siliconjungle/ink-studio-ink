module Studio.RenderStageCurvesTests;

import "std:json" as json;
import "render_look_fixture.ink" as f;
import "render_scene_fixture.ink" as tones;
import "../src/render_stage_settings.ink" as settings;
import "../src/render_stage_scene.ink" as stage;
import "../src/render_stage_stack.ink" as look;
import "../src/render_color_stages.ink" as c;
import "../src/surface_look.ink" as scene;
import "../src/pixel_look.ink" as pixel;
import "../src/geometry_math.ink" as g;

// render-stages.js prepare and apply, Studio ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// The display transfer clamps uncurved RGB before selecting channel
// stops. Ramps instead address the original luminance. Packed colors
// and normalized triples pass through RenderStages.albedo.
fn path(raw:json.Json,paint:scene.Palette)->Result<settings.Stack,String> {
    let op=json.object([f.pair("type",json.text("curves")),f.pair("curves",raw)]);
    let data=json.object([f.pair("name",json.text("Path")),f.pair("steps",json.array([op]))]);
    return settings.stackFrom(data,paint);
}
fn close(a:c.RGB,b:c.RGB)->Bool {
    return g.abs(a.r-b.r)<1e-12f64 && g.abs(a.g-b.g)<1e-12f64 && g.abs(a.b-b.b)<1e-12f64;
}
fn sampled(stack:settings.Stack,input:c.RGB,expected:c.RGB)->Bool {
    return close(pixel.stackSample(stack.steps,input,0,stack.amount),expected);
}
fn named(id:String,x:String,y:String,mode:String,after:json.Json)->json.Json {
    return json.object([f.pair("id",json.text(id)),f.pair("at",f.number(x)),f.pair("value",f.number(y)),
        f.pair("interpolation",json.text(mode)),f.pair("out",after)]);
}
fn incoming(x:String,y:json.Json,before:json.Json)->json.Json {
    return json.object([f.pair("at",f.number(x)),f.pair("value",y),f.pair("in",before)]);
}
fn repeated(values:List<json.Json>,mode:String)->json.Json {
    return json.object([f.pair("address",json.text("repeat")),f.pair("interpolation",json.text(mode)),
        f.pair("stops",json.array(values))]);
}
fn red(first:json.Json,second:json.Json)->json.Json {
    let a=named("A.start","0.1","0.7","bezier",first);
    let b=incoming("0.6",f.number("0.15"),second);
    return tones.stops([a,b,tones.point("0.95","0.4")]);
}
fn originalChannels()->json.Json {
    let r=red(tones.point("0.16","0.95"),tones.point("0.55","0.98"));
    let green=repeated([tones.point("0.125","0.2"),tones.point("0.375","0.4"),tones.point("0.625","0.6")],"step");
    let pairs=[tones.point("0","0.2"),tones.point("0.35","0.3"),tones.point("1","0.55")];
    let blue=json.object([f.pair("interpolation",json.text("smooth")),f.pair("stops",json.array(pairs))]);
    let channels=json.object([f.pair("red",r),f.pair("green",green),f.pair("blue",blue)]);
    return f.obj("channels",channels);
}
fn original()->Result<settings.Stack,String> {return path(originalChannels(),settings.resources().paint);}
fn test_full_scene_preserves_authored_bezier_controls_and_hold_edges()->Bool {
    let op=json.object([f.pair("type",json.text("curves")),f.pair("curves",originalChannels())]);
    let raw=json.array([tones.stack("Path",[op])]);
    let prepared=stage.prepare(raw,settings.resources(),None);
    let input=c.rgb(0.2f64,0.45f64,0.6f64);
    let want=c.rgb(0.8381528904884206f64,0.4f64,0.3824988620846609f64);
    return prepared.fold(fn(p)=>close(look.sample(p.book,0,input),want),fn(e)=>false);
}
fn test_independent_scalar_bezier_step_and_smooth_paths()->Bool {
    return original().fold(fn(s)=>sampled(s,c.rgb(0.2f64,0.45f64,0.6f64),
        c.rgb(0.8381528904884206f64,0.4f64,0.3824988620846609f64)),fn(e)=>false);
}
fn test_the_right_stop_owns_the_exact_step_and_repeat_wraps_at_the_last_knot()->Bool {
    return original().fold(fn(s)=>sampled(s,c.rgb(0.6f64,0.375f64,1f64),c.rgb(0.15f64,0.4f64,0.55f64)) &&
        sampled(s,c.rgb(0.425f64,0.625f64,0.02f64),c.rgb(0.7679650407424736f64,0.2f64,0.20094227405247816f64)),
        fn(e)=>false);
}
fn test_out_of_gamut_values_clamp_before_the_backward_repeat()->Bool {
    return original().fold(fn(s)=>sampled(s,c.rgb(-0.2f64,0f64,1.3f64),c.rgb(0.7f64,0.4f64,0.55f64)),fn(e)=>false);
}
fn ramp()->Result<settings.Stack,String> {
    let tint=json.array([f.number("0.05"),f.number("0.25"),f.number("0.85")]);
    let a=json.object([f.pair("at",f.number("-0.125")),f.pair("value",tint),f.pair("out",tones.point("0.05","0.4"))]);
    let b=incoming("0.875",json.text("#894321"),tones.point("0.625","0.8"));
    let rows=json.object([f.pair("interpolation",json.text("bezier")),f.pair("stops",json.array([a,b]))]);
    let channel=repeated([tones.point("0.1","0.85"),tones.point("0.4","0.31")],"linear");
    let raw=json.object([f.pair("ramp",rows),f.pair("channels",f.obj("red",channel))]);
    return path(raw,settings.resources().paint);
}
fn test_a_ramp_handle_drives_color_blend_before_the_red_channel()->Bool {
    return ramp().fold(fn(s)=>sampled(s,c.rgb(0.2f64,0.45f64,0.6f64),
        c.rgb(0.3961618851321569f64,0.2582663250733344f64,0.404109839946602f64)) &&
        sampled(s,c.black(),c.rgb(0.7550550447942093f64,0.25344249228217774f64,0.6999715844708747f64)),fn(e)=>false);
}
fn test_an_extended_ramp_can_end_before_white()->Bool {
    return ramp().fold(fn(s)=>sampled(s,c.rgb(1f64,1f64,1f64),
        c.rgb(0.6029411764705884f64,0.2627450980392157f64,0.12941176470588237f64)),fn(e)=>false);
}
fn rolePaint()->scene.Palette {
    let slots=json.array([f.number("1"),f.number("2")]);
    return scene.Palette{colors:[0x162035,0x009933,0x669933],roles:[f.pair("leaf",slots)]};
}
fn roleRamp(name:String)->Result<settings.Stack,String> {
    let raw=tones.stops([tones.point("0","0"),tones.color("1",name)]);
    return path(f.obj("ramp",raw),rolePaint());
}
fn test_the_driver_reads_role_stops_from_the_supplied_paint_before_presentation()->Bool {
    let stops=tones.stops([tones.point("0","0"),tones.color("1","leaf.1")]);
    let op=json.object([f.pair("type",json.text("curves")),f.pair("curves",f.obj("ramp",stops))]);
    let raw=json.array([tones.stack("Foliage",[op])]);
    let assets=settings.Resources{..settings.resources(),paint:rolePaint()};
    let prepared=stage.prepare(raw,assets,None);
    let input=c.rgb(0.2f64,0.45f64,0.6f64);
    let want=c.rgb(0.21098039215686276f64,0.31410784313725487f64,0.20472549019607844f64);
    return prepared.fold(fn(p)=>close(look.sample(p.book,0,input),want),fn(e)=>false);
}
fn test_ramp_palette_indices_and_role_stops_resolve_in_the_scene()->Bool {
    return roleRamp("leaf.1").fold(fn(s)=>sampled(s,c.rgb(0.2f64,0.45f64,0.6f64),
        c.rgb(0.21098039215686276f64,0.31410784313725487f64,0.20472549019607844f64)),fn(e)=>false) &&
        roleRamp("missing").fold(fn(s)=>false,fn(e)=>true);
}
fn rejected(value:json.Json)->Bool {
    return path(f.obj("channels",f.obj("red",value)),settings.resources().paint).fold(fn(s)=>false,fn(e)=>true);
}
fn test_crossed_handles_invalid_outputs_and_empty_paths_are_rejected()->Bool {
    return rejected(red(tones.point("0.52","0.7"),tones.point("0.2","0.8"))) &&
        rejected(red(tones.point("0.15","1.2"),tones.point("0.3","0.8"))) && rejected(tones.stops([]));
}
fn test_stop_ids_and_input_coordinates_must_remain_distinct()->Bool {
    let control=tones.point("0.125","0.6");
    let a=named("Left","0","0","linear",control);
    let b=named("Left","1","1","linear",control);
    let bad=named("3rd","1","1","linear",control);
    return rejected(tones.stops([a,b])) && rejected(tones.stops([a,bad])) &&
        rejected(tones.stops([a,tones.point("0","0.75")])) && rejected(tones.stops([a,tones.point("1.2","0")]));
}
