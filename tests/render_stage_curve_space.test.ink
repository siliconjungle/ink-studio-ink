module Studio.RenderStageCurveSpaceTests;

import "std:json" as json;
import "render_look_fixture.ink" as f;
import "render_table_fixture.ink" as t;
import "../src/render_color_stages.ink" as c;
import "../src/render_stage_settings.ink" as settings;
import "../src/pixel_look.ink" as pixel;

// ee23e527 render-stages.prepare(...)[0].stack.sample(...) before the
// display quantizer. The middle sample extends beyond working sRGB.
fn prepare(op:json.Json)->Result<settings.Stack,String> {
    return settings.stack(json.object([t.key("name","Transfer"),f.pair("steps",json.array([op]))]));
}
fn colors(steps:List<pixel.Step>,expected:List<c.RGB>)->Bool {
    let inputs=[t.unit(),c.rgb(-0.2f64,0.3f64,1.1f64),c.rgb(0.8f64,0.2f64,0.01f64)];
    var ok:Bool=true;
    var i:u32=0;
    for value in inputs {
        let out=pixel.checkedStack(steps,value,0,1f64);
        ok=ok && out.fold(fn(rgb)=>t.near(rgb,expected.at_or(i,t.extended())),fn(e)=>false);
        i=i+1;
    }
    return ok;
}
fn matches(op:json.Json,expected:List<c.RGB>)->Bool {
    let s=prepare(op);
    return s.fold(fn(stack)=>colors(stack.steps,expected),fn(e)=>false);
}
fn test_ramp_stops_mix_extended_triples_with_display_rgb_in_the_declared_output()->Bool {
    let expected=[c.rgb(-0.03430311632146088f64,0.4451967119283587f64,0.6044951194992525f64),
        c.rgb(0.02621392252786724f64,0.4119738433166899f64,0.5728489252289107f64),
        c.rgb(0.024452156208073058f64,0.41299520508489357f64,0.5738217855656041f64)];
    return matches(t.curve(t.ramp(),[]),expected);
}
fn test_a_missing_channel_passes_through_both_primaries_before_leaving_the_contract()->Bool {
    let expected=[c.rgb(-0.18058183600670372f64,0.4525513886869363f64,0.6008299376372835f64),
        c.rgb(-0.11048012546850569f64,0.29851325625707986f64,1.099867275463874f64),
        c.rgb(0.46965822987952416f64,0.2411771874207126f64,0.08202359246593582f64)];
    return matches(t.curve(t.redOnly(),[]),expected);
}
fn test_scalar_handles_and_values_can_extend_beyond_the_working_space()->Bool {
    let expected=[c.rgb(0.2f64,0.45f64,0.7741793785177595f64),
        c.rgb(-0.2f64,0.3f64,1.15f64),
        c.rgb(0.8f64,0.2f64,0.03348366165949032f64)];
    return matches(t.curve(t.bezier(),[]),expected);
}
fn test_a_step_can_replace_the_input_and_output_contract_of_its_curve()->Bool {
    let expected=[c.rgb(0.5052679748302644f64,0.45f64,0.6f64),
        c.rgb(0.4315336830063956f64,0.3f64,1.1f64),
        c.rgb(0.886589765705189f64,0.2f64,0.01f64)];
    return matches(t.curve(t.redOnly(),[f.pair("color",t.linear())]),expected);
}
fn rejected(doc:json.Json)->Bool {
    return prepare(t.curve(doc,[])).fold(fn(s)=>false,fn(e)=>true);
}
fn test_extended_scalar_stops_require_an_explicit_contract()->Bool {
    let red=f.obj("red",t.two("-0.25","-0.05","0.75","0.9"));
    return rejected(f.obj("channels",red));
}
fn test_ramp_handles_remain_unit_weights_in_an_extended_color_contract()->Bool {
    let a=json.object([f.pair("at",f.number("0")),f.pair("value",json.text("#001122")),
        t.key("interpolation","bezier"),f.pair("out",t.numbers(["0.1","-0.1"]))]);
    let b=json.array([f.number("1"),json.text("#ffffff")]);
    let ramp=f.obj("stops",json.array([a,b]));
    return rejected(json.object([f.pair("color",t.wide()),f.pair("ramp",ramp)]));
}
