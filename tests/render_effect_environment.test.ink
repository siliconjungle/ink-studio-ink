module Studio.RenderEffectEnvironmentTests;

import "../src/render_effect_lighting.ink" as light;
import "../src/render_effect_environment.ink" as env;
import "../src/surface_look.ink" as look;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;
import "render_material_fixture.ink" as a;
import "std:json" as j;

// ee23e527 SurfaceLook.shade with one reflection layer over
// [.07,.24,.67], normal and view as supplied, palette [0,0xf7ad82].
fn colors()->look.Palette {return look.Palette{colors:[0,0xf7ad82],roles:[]};}
fn paint(sky:j.Json)->List<j.Member> {
    return [a.text("horizon","#313144"),a.member("sky",sky),a.text("ground","#65ad4b"),
        a.n("f0","0.25"),a.n("power","2.75"),a.n("strength","0.84")];
}
fn painted()->List<j.Member> {return paint(j.text("#e9fd31"));}
fn front()->r.Point {return r.identity().y;}
fn side()->r.Point {return r.identity().z;}
fn oblique()->r.Point {return r.point(0f64,0.6f64,0.8f64);}
fn shade(settings:List<j.Member>,normal:r.Point,view:r.Point)->Result<r.Point,String> {
    let m=[a.text("type","reflection")].concat(settings);
    let rule=light.kind(m,colors(),0f64)?;
    let layer=light.Layer{kind:rule,strength:look.value(m,"strength",1f64),material:false};
    let axis=light.Geometry{normal:r.unit(normal),view:view,sun:front(),visibility:0f64};
    return Ok(light.layer(r.point(0.07f64,0.24f64,0.67f64),layer,axis));
}
fn same(q:Result<r.Point,String>,expected:r.Point)->Bool {
    return q.fold(fn(c)=>g.len(r.sub(c,expected))<1e-11f64,fn(e)=>false);
}
fn test_normal_incidence_reflects_four_percent_of_the_default_sky()->Bool {
    return same(shade([],front(),front()),r.point(0.0912f64,0.2616f64,0.682f64));
}
fn test_vertical_face_seen_from_above_reflects_the_ground_at_grazing()->Bool {
    return same(shade([],side(),front()),r.point(0.21f64,0.23f64,0.28f64));
}
fn test_horizontal_face_seen_sideways_reflects_the_horizon()->Bool {
    return same(shade([],front(),side()),r.point(0.86f64,0.91f64,0.97f64));
}
fn test_oblique_upward_normal_blends_to_sky_prior_to_fresnel_weighting()->Bool {
    return same(shade([],front(),oblique()),r.point(0.098434472f64,0.267920596f64,0.68494912f64));
}
fn test_authored_exponent_and_colors_follow_both_sides_of_the_horizon()->Bool {
    let top=r.point(0.26056638055266546f64,0.40349961593285955f64,0.5484615368665421f64);
    let bottom=r.point(0.1340026676597963f64,0.31884633866653345f64,0.5872987855655531f64);
    return same(shade(painted(),front(),oblique()),top) && same(shade(painted(),side(),oblique()),bottom);
}
fn test_emitter_has_no_scene_callback_and_reflects_the_authored_environment()->Bool {
    let palette=painted().concat([a.text("source","scene")]);
    let expected=r.point(0.21851269968440515f64,0.40684632333858683f64,0.4581586541430652f64);
    return same(shade(palette,r.point(0.98f64,0.2f64,0.1f64),oblique()),expected);
}
fn test_steps_quantize_the_combined_response_and_strength()->Bool {
    let expected=r.point(0.2527450980392157f64,0.3967892156862745f64,0.5534497549019608f64);
    return same(shade(painted().concat([a.n("steps","4")]),front(),oblique()),expected);
}
fn test_palette_index_overrides_only_the_sky_endpoint()->Bool {
    let expected=r.point(0.2726429115090945f64,0.3344908676104083f64,0.618332894543024f64);
    return same(shade(paint(j.number("1")),front(),oblique()),expected);
}
fn test_altered_color_stage_cannot_turn_a_reflection_into_base_paint()->Bool {
    let raw=j.object([a.text("type","reflection"),a.text("stage","material")]);
    return light.append([],raw).fold(fn(q)=>length(q.filter(fn(row)=>row.material))==0 && length(q)==1,fn(e)=>false);
}
fn test_illegal_source_or_light_ramp_is_rejected_before_selecting_a_surface()->Bool {
    let bad=env.prepare([a.text("source","planar")],colors(),0f64);
    let stops=j.array([j.array([j.number("0"),j.text("#ef9054")]),j.array([j.number("1"),j.text("#1069aa")])]);
    let ramp=env.prepare([a.member("lightingRamp",a.set("stops",stops))],colors(),0f64);
    return bad.fold(fn(q)=>false,fn(e)=>true) && ramp.fold(fn(q)=>false,fn(e)=>true);
}
