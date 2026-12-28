module Studio.RenderEffectRingsTests;

import "std:json" as j;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;
import "../src/render_effect_lighting.ink" as light;
import "../src/render_effect_finish.ink" as shine;
import "render_material_fixture.ink" as a;

// ee23e527 SurfaceLook.prepare and shade. Authored normals can use skew
// axes and negative amplitude. The field API has independent validation.
fn first(period:String)->j.Json {
    return j.object([a.member("at",a.rgb("0.3","-0.2","0.1")),a.n("start","0.2"),
        a.n("repeat",period),a.n("strength","0.82")]);
}
fn normal()->j.Json {
    let next=j.object([a.member("at",a.rgb("0.1","0","0.3")),a.n("start","-0.2"),a.n("strength","-0.67")]);
    return j.object([a.text("type","rings"),a.text("cadence","water"),a.n("amplitude","-0.45"),a.n("scale","0.53"),
        a.member("axis",a.rgb("1","2","0")),a.member("cross",a.rgb("1","0","1")),a.n("damping","-2"),
        a.member("drops",j.array([first("1.2"),next]))]);
}
fn actual(t:f64,footprint:f64)->r.Point {
    let raw=j.object([a.member("normal",normal()),a.member("origin",a.rgb("0.1","0.2","-0.15")),a.n("scale","0.8")]);
    let y=r.identity().y;
    let q=light.Geometry{normal:y,view:r.point(0.6f64,0.8f64,0f64),sun:y,visibility:1f64};
    let vertex=r.point(0.35f64,0.28f64,0.32f64);
    return shine.shape(raw).fold(fn(s)=>shine.orient(s,q,vertex,t,footprint).axis.normal,fn(e)=>r.zero());
}
fn test_local_drops_and_axes_follow_the_scaled_shifted_sampling_space()->Bool {
    let expected=r.point(-0.23839059117503203f64,0.9549432453171993f64,-0.1767860974801854f64);
    return g.len(r.sub(actual(0.39f64,0f64),expected))<1e-11f64;
}
fn test_footprint_is_scaled_to_material_space_before_ring_fade()->Bool {
    let expected=r.point(-0.1405510575445041f64,0.9845717284172202f64,-0.10423009078308065f64);
    return g.len(r.sub(actual(0.39f64,0.24f64),expected))<1e-11f64 && actual(0.39f64,0.45f64)==r.identity().y;
}
fn test_only_the_repeater_returns_after_the_one_shot_leaves()->Bool {
    let expected=r.point(-0.028717834831921422f64,0.9994017259771308f64,-0.019273714652296256f64);
    return g.len(r.sub(actual(1.59f64,0f64),expected))<1e-11f64;
}
fn valid(m:List<j.Member>)->Bool {
    let raw=a.set("normal",j.object([a.text("type","rings")].concat(m)));
    return shine.shape(raw).fold(fn(s)=>true,fn(e)=>false);
}
fn test_empty_drops_is_a_quiet_normal_but_missing_drops_is_invalid()->Bool {
    return valid([a.member("drops",j.array([]))]) && !valid([]) && !valid([a.text("drops","")]);
}
fn test_sixty_four_drops_are_supported_and_the_sixty_fifth_is_rejected()->Bool {
    let entries=buffer_fill(64,first("1")).freeze();
    return valid([a.member("drops",j.array(entries))]) && !valid([a.member("drops",j.array(entries.concat([first("1")])))]);
}
fn test_each_drop_has_a_full_finite_position_and_its_own_positive_repeat()->Bool {
    let pair=a.set("at",a.pair("1","2"));
    return !valid([a.member("drops",j.array([pair]))]) && !valid([a.member("drops",j.array([first("1"),first("0")]))]);
}
fn test_non_numeric_width_amplitude_and_foreign_clock_fail_preparation()->Bool {
    let row=a.member("drops",j.array([first("1")]));
    return !valid([row,a.text("width","wide")]) && !valid([row,a.text("amplitude","no")]) &&
        !valid([row,a.text("cadence","field")]);
}
