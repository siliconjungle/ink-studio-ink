module Studio.RenderEffectPatternsTests;
import "../src/render_effect_patterns.ink" as patterns;
import "../src/render_effect_registry.ink" as reg;
import "../src/rig.ink" as r;
import "render_projection_fixture.ink" as art;

fn invalid(green:String,width:String)->Bool {
    let raw=[art.member("bands",art.bands(green,width))];
    return patterns.prepare("bands",raw,art.palette(),reg.empty()).fold(fn(v)=>false,fn(e)=>true);
}
fn test_field_band_stops_must_increase_and_edge_must_fit_inside_the_first_stop()->Bool {
    return invalid("0.1","0.04") && invalid("0.3","0.21") && !invalid("0.3","0.2");
}
fn test_invalid_raster_bytes_and_unknown_shaders_are_rejected_while_preparing()->Bool {
    let raw=[art.member("raster",art.rgba("256"))];
    return patterns.prepare("raster",raw,art.palette(),reg.empty()).fold(fn(v)=>false,fn(e)=>true) &&
        patterns.prepare("fade",art.fade(),art.palette(),reg.empty()).fold(fn(v)=>false,fn(e)=>true);
}
fn test_named_shader_keys_match_the_context_and_do_not_override_raster_art()->Bool {
    let c=reg.context(reg.empty().fields,["fade","raster"]).fold(fn(q)=>q,fn(e)=>reg.empty());
    let shader=patterns.prepare("fade",art.fade(),art.palette(),c);
    let image=patterns.prepare("raster",art.raster(),art.palette(),c);
    return shader.fold(fn(q)=>q.mode==patterns.Mode.Shader("fade"),fn(e)=>false) &&
        image.fold(fn(q)=>q.palette==[r.point(1f64,0f64,0f64),r.point(0f64,1f64,34f64/255f64)],fn(e)=>false);
}
fn test_coverage_uses_a_distance_in_one_repeat_before_antialiasing()->Bool {
    return patterns.distance("stripes",4f64,-0.75f64,0f64)==0.25f64 &&
        patterns.distance("hatch",1.25f64,2.25f64,0f64)==0f64 &&
        patterns.distance("chevrons",2.25f64,0.75f64,0f64)==0f64 &&
        patterns.distance("rings",0.5f64,0.5f64,0f64)==0.27f64 &&
        patterns.distance("dots",0.5f64,0.5f64,0f64)==0f64 &&
        patterns.distance("checker",-0.5f64,0f64,0f64)==1f64 &&
        patterns.distance("contour",0f64,0f64,2.375f64)==0.375f64;
}
