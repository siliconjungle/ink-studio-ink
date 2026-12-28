module Studio.RenderStageSpaceTests;

import "std:json" as json;
import "render_look_fixture.ink" as f;
import "render_table_fixture.ink" as t;
import "../src/render_color_stages.ink" as c;
import "../src/render_stage_space.ink" as space;
import "../src/render_stage_colors.ink" as colors;

// color-space.js convert, source ee23e527. Input and output descriptors
// can use different transfer functions and asymmetric channel ranges.
fn matching(a:space.Profile,b:space.Profile,v:c.RGB,want:c.RGB)->Bool {
    return space.convert(a,b,v).fold(fn(rgb)=>t.near(rgb,want),fn(e)=>false);
}
fn from(a:json.Json,target:json.Json,v:c.RGB,want:c.RGB)->Bool {
    let first=colors.descriptor(a);
    let second=colors.descriptor(target);
    return first.fold(fn(p)=>second.fold(fn(q)=>matching(p,q,v,want),fn(e)=>false),fn(e)=>false);
}
fn output(spec:json.Json,want:c.RGB)->Bool {
    return from(json.text("srgb"),spec,t.extended(),want);
}
fn range(name:String,lo:String,hi:String,policy:String)->json.Json {
    return json.object([t.key("space",name),f.pair("range",t.numbers([lo,hi])),t.key("outOfRange",policy)]);
}
fn test_p3_primary_conversion_and_each_declared_channel_range()->Bool {
    let encoded=c.rgb(0.14865232994731004f64,0.687710783664928f64,1.163207041055233f64);
    let linear=c.rgb(-0.2307012750546274f64,0.8613733750625922f64,1.2298342520338679f64);
    return output(json.text("display-p3"),encoded) && output(t.p3Input(),linear);
}
fn test_extended_srgb_does_not_discard_negative_or_overbright_channels()->Bool {
    let lin=c.rgb(-0.07323895587840543f64,0.44798841244188325f64,1.5168374366863642f64);
    let back=c.rgb(0.9945315630268515f64,-0.18182565280847027f64,0.16626565539713528f64);
    return output(json.text("srgb-linear"),lin) &&
        from(json.text("display-p3"),json.text("srgb"),c.rgb(0.91f64,0.07f64,0.21f64),back);
}
fn test_conversion_bounds_the_output_after_primary_conversion()->Bool {
    let clipped=range("display-p3-linear","-1","1","clamp");
    let limit=c.rgb(-0.9614025501092548f64,-0.13862662493740785f64,1f64);
    return output(clipped,limit);
}
fn test_nonunit_input_is_normalized_before_expanding_the_destination_range()->Bool {
    let first=range("srgb","16","235","preserve");
    let want=c.rgb(0.0502338116295928f64,0.1709853983473555f64,0.762601475372797f64);
    let second=range("display-p3-linear","-1","1","preserve");
    let target=range("srgb-linear","0","255","preserve");
    let packed=c.rgb(74.11509564317143f64,195.27169629411395f64,53.09795713972753f64);
    return from(first,json.text("display-p3-linear"),c.rgb(52f64,116f64,217f64),want) &&
        from(second,target,c.rgb(-0.25f64,0.5f64,-0.5f64),packed);
}
fn test_both_extended_transfer_knees_keep_their_sign()->Bool {
    let mid=range("srgb-linear","-1","1","preserve");
    let encoded=c.rgb(-0.04044993599999986f64,0.04044993599999986f64,1.1027948987207226f64);
    let decoded=c.rgb(-0.0031308049535603713f64,0.0031308049535603713f64,1.6659398809545145f64);
    return from(mid,json.text("srgb"),c.rgb(-1.0062616f64,-0.9937384f64,1.5f64),encoded) &&
        from(json.text("srgb"),json.text("srgb-linear"),c.rgb(-0.04045f64,0.04045f64,1.25f64),decoded);
}
fn test_identity_space_respects_both_policies_in_source_then_destination_order()->Bool {
    let strict=space.Profile{..space.working(),policy:"error"};
    let clamp=space.Profile{..space.working(),policy:"clamp"};
    let excursion=t.extended();
    return matching(clamp,strict,excursion,c.rgb(0f64,0.7f64,1f64)) &&
        space.convert(strict,clamp,excursion).fold(fn(value)=>false,fn(e)=>true) &&
        matching(strict,clamp,c.rgb(1.0000000000000002f64,0.5f64,0f64),c.rgb(1f64,0.5f64,0f64));
}
fn bad(raw:json.Json)->Bool {return colors.descriptor(raw).fold(fn(p)=>false,fn(e)=>true);}
fn test_incomplete_or_nonincreasing_ranges_and_unknown_transfers_are_rejected()->Bool {
    let invalid=json.object([f.pair("min",t.numbers(["0","0","0"])),f.pair("max",t.numbers(["0","1","1"]))]);
    return bad(json.text("rgb")) && bad(f.obj("space",json.text("xyz"))) && bad(f.obj("range",invalid)) &&
        bad(range("display-p3","0","0","preserve")) && bad(range("srgb","-1e308","1e308","preserve")) &&
        bad(range("srgb","0","1","clip"));
}
fn test_empty_contract_supplies_both_defaults_and_null_is_rejected()->Bool {
    return colors.settings(json.object([])).fold(fn(k)=>k.input==space.working() && k.output==space.working(),fn(e)=>false) &&
        colors.settings(json.null()).fold(fn(p)=>false,fn(e)=>true) &&
        colors.settings(f.obj("unknown",json.object([]))).fold(fn(p)=>false,fn(e)=>true);
}
