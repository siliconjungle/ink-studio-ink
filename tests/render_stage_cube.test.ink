module Studio.RenderStageCubeTests;

import "std:json" as json;
import "render_look_fixture.ink" as f;
import "render_table_fixture.ink" as t;
import "../src/render_color_stages.ink" as c;
import "../src/render_stage_cube.ink" as table;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83, color-lut.js
// prepare(spec).sample(...) and .apply(...) with identical RGB triples.
fn same(value:Result<c.RGB,String>,want:c.RGB)->Bool {
    return value.fold(fn(actual)=>t.near(actual,want),fn(err)=>false);
}
fn colors(raw:json.Json,input:c.RGB,want:c.RGB)->Bool {
    return table.prepare(raw).fold(fn(p)=>same(table.sample(p,input),want),fn(e)=>false);
}
fn test_red_fastest_storage_distinguishes_tetrahedral_and_trilinear_interpolation()->Bool {
    let tri=t.document([t.key("interpolation","trilinear")]);
    return colors(t.document([]),t.unit(),c.rgb(0.2515f64,0.546f64,0.5405f64)) &&
        colors(tri,t.unit(),c.rgb(0.2509f64,0.60036f64,0.56764f64));
}
fn branches(p:table.Lookup)->Bool {
    let input=[c.rgb(0.7f64,0.4f64,0.1f64),
        c.rgb(0.7f64,0.1f64,0.4f64),
        c.rgb(0.4f64,0.1f64,0.7f64),
        c.rgb(0.4f64,0.7f64,0.1f64),
        c.rgb(0.1f64,0.7f64,0.4f64),
        c.rgb(0.1f64,0.4f64,0.7f64),
        c.rgb(0.7f64,0.7f64,0.4f64),
        c.rgb(0.7f64,0.4f64,0.7f64),
        c.rgb(0.4f64,0.7f64,0.7f64)];
    let original=[c.rgb(0.565f64,0.3805f64,0.176f64),
        c.rgb(0.613f64,0.2485f64,0.338f64),
        c.rgb(0.376f64,0.3235f64,0.596f64),
        c.rgb(0.385f64,0.6055f64,0.206f64),
        c.rgb(0.22f64,0.7195f64,0.404f64),
        c.rgb(0.163f64,0.5695f64,0.632f64),
        c.rgb(0.625f64,0.5695f64,0.413f64),
        c.rgb(0.673f64,0.4375f64,0.575f64),
        c.rgb(0.46f64,0.6835f64,0.611f64)];
    return repeat_until(9,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>
        same(table.sample(p,input.at_or(i,t.unit())),original.at_or(i,t.extended())));
}
fn test_all_six_coordinate_orders_and_three_ties_follow_the_pinned_storage_strides()->Bool {
    return table.prepare(t.document([])).fold(fn(p)=>branches(p),fn(e)=>false);
}
fn test_declared_domains_are_evaluated_in_the_input_color_units_only_on_apply()->Bool {
    let sample=c.rgb(0.4315f64,0.368375f64,0.5385f64);
    let applied=c.rgb(0.03069759525736263f64,0.3493260110579097f64,0.3335347121028951f64);
    return table.prepare(t.wideTable()).fold(fn(p)=>p.title==Some("Cloud") &&
        same(table.sample(p,t.unit()),sample) && same(table.apply(p,t.unit()),applied),fn(e)=>false);
}
fn test_outside_the_table_both_kernels_extend_their_outer_cell_only_on_request()->Bool {
    let outside=t.extended();
    let mode=t.key("domainPolicy","extrapolate");
    let tri=t.document([mode,t.key("interpolation","trilinear")]);
    return colors(t.document([]),outside,c.rgb(0.143f64,0.836f64,0.855f64)) &&
        colors(t.document([mode]),outside,c.rgb(-0.095f64,0.941f64,1.015f64)) &&
        colors(tri,outside,c.rgb(-0.1177f64,0.90307f64,1.00358f64));
}
fn strict(p:table.Lookup)->Bool {
    let rounding=c.rgb(1.0000000000000002f64,1f64,1f64);
    return table.sample(p,t.extended()).fold(fn(rgb)=>false,fn(e)=>true) &&
        table.apply(p,t.extended()).fold(fn(rgb)=>false,fn(e)=>true) &&
        same(table.sample(p,rounding),c.rgb(1f64,0.88f64,0.89f64));
}
fn test_strict_policy_rejects_a_real_excursion_but_accepts_one_ulp()->Bool {
    let input=t.document([t.key("domainPolicy","error")]);
    return table.prepare(input).fold(fn(p)=>strict(p),fn(e)=>false);
}
fn test_optional_version_and_format_preserve_the_title_and_source_rows()->Bool {
    let raw=t.document([t.key("format","ink-studio/lut"),f.pair("version",f.number("1"))]);
    return table.prepare(raw).fold(fn(p)=>length(p.cube.data)==8 && p.title==Some("Cloud") &&
        p.cube.data.at_or(1,t.unit())==c.rgb(0.8f64,0.25f64,0.1f64),fn(e)=>false);
}
fn invalid(raw:json.Json)->Bool {return table.prepare(raw).fold(fn(p)=>false,fn(e)=>true);}
fn bad(key:String,value:json.Json)->Bool {return invalid(t.document([f.pair(key,value)]));}
fn test_format_and_rgb_layout_are_checked_before_sampling()->Bool {
    return bad("format",json.text("raw")) && bad("version",f.number("2")) && bad("interpolation",json.text("flat")) &&
        bad("unknown",json.null()) && bad("domainPolicy",json.text("wrap")) && bad("color",json.null());
}
fn incomplete(size:String,row:json.Json)->Bool {
    return invalid(json.object([f.pair("size",f.number(size)),f.pair("data",row)]));
}
fn test_invalid_sizes_missing_cells_and_degenerate_domains_are_rejected()->Bool {
    return incomplete("1",t.data()) && incomplete("257",t.data()) && incomplete("2.1",t.data()) &&
        incomplete("2",t.low()) && bad("domainMax",t.low()) && bad("domainMin",t.numbers(["0","0"]));
}
