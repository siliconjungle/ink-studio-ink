module Studio.RenderLookTemplatesTests;

import "std:json" as json;
import "../src/render_look_templates.ink" as t;
import "../src/render_field_query.ink" as q;
import "../src/render_look_inputs.ink" as inputs;
import "../src/pixel_values.ink" as v;
import "render_look_fixture.ink" as f;
import "render_driven_fixture.ink" as fixture;

// ee23e527 look-inputs.resolve at time .75. Strength .75 scales the
// authored stack amount .8. The two independent step.amount and
// saturation parameters come from different keys on one probe.
fn read(raw:Option<json.Json>,path:List<String>)->json.Json {
    let reply=q.ok(raw.fold(fn(value)=>value,fn(unit)=>json.null()));
    return q.read(reply,path).fold(fn(value)=>value,fn(unit)=>json.null());
}
fn matched(output:t.Resolved)->Bool {
    return v.number(read(output.stack,["amount"]))==0.6000000000000001f64 &&
        v.number(read(output.stack,["steps","0","stops"]))==0.5f64 &&
        v.number(read(output.stack,["steps","1","amount"]))==0.125f64 &&
        v.number(read(output.stack,["steps","1","factor"]))==1.2f64 &&
        read(output.stack,["name"])==json.text("Well") && read(output.mask,["invert"])==json.boolean(false) &&
        v.number(read(output.mask,["range","1"]))==0.5f64;
}
fn test_parameters_reach_nested_steps_and_axis_without_changing_the_authored_stack()->Bool {
    let s=fixture.paint();
    return fixture.scene(s,0.75f64).fold(fn(out)=>matched(out),fn(e)=>false) &&
        read(s.stack,["steps","0","stops"])==f.param("stops") && read(s.mask,["invert"])==f.param("invert");
}
fn test_a_replacement_containing_another_parameter_is_opaque()->Bool {
    let x=json.object([f.pair("leaf",f.param("outer")),f.pair("other",json.array([f.param("inner")]))]);
    let params=[f.pair("outer",f.param("inner")),f.pair("inner",f.number("3"))];
    let wanted=json.object([f.pair("leaf",f.param("inner")),f.pair("other",json.array([f.number("3")]))]);
    return t.substitute(x,params).fold(fn(y)=>y==wanted,fn(err)=>false);
}
fn invalid(raw:json.Json)->Bool {
    let params=[f.pair("x",json.null())];
    return t.substitute(raw,params).fold(fn(y)=>false,fn(err)=>true);
}
fn test_unknown_malformed_and_ambiguous_substitutions_fail_at_any_depth()->Bool {
    let extra=json.object([f.pair("$param",json.text("x")),f.pair("other",json.boolean(false))]);
    return invalid(f.obj("deep",json.array([f.param("gone")]))) && invalid(extra) &&
        invalid(f.obj("$param",f.number("1"))) && !invalid(f.param("x"));
}
fn test_a_root_parameter_can_replace_the_whole_stack_before_strength_is_applied()->Bool {
    let s=t.Layout{..t.empty(),stack:Some(f.param("look"))};
    let row=f.scene(0.75f64);
    return row.fold(fn(snap)=>root(s,f.first(snap)),fn(e)=>false);
}
fn root(s:t.Layout,active:inputs.ResultRow)->Bool {
    let stack=f.obj("steps",json.array([]));
    let row=inputs.ResultRow{..active,params:[f.pair("look",stack)]};
    return t.resolve(s,row).fold(fn(out)=>v.number(read(out.stack,["amount"]))==0.75f64,fn(e)=>false);
}
fn test_explicit_mask_override_does_not_try_to_resolve_a_disabled_template()->Bool {
    let s=t.Layout{..fixture.frame(),mask:Some(f.param("unknown"))};
    return fixture.scene(s,0.75f64).fold(fn(row)=>row.mask==Some(json.boolean(false)),fn(err)=>false);
}
fn colors()->json.Json {return json.array([json.text("new")]);}
fn test_explicit_swatches_override_the_template_but_keep_substituted_matching_options()->Bool {
    let policy=json.object([f.pair("match",f.obj("opacity",f.param("sat"))),f.pair("palette",json.array([json.text("old")]))]);
    let doc=t.Layout{..t.empty(),palette:Some(policy),swatches:Some(colors())};
    return fixture.scene(doc,0.75f64).fold(fn(out)=>read(out.palette,["palette"])==colors() &&
        v.number(read(out.palette,["match","opacity"]))==1.2f64,fn(e)=>false);
}
fn test_swatches_alone_create_a_palette_but_an_explicit_false_disables_it()->Bool {
    let plain=t.Layout{..t.empty(),swatches:Some(colors())};
    let blocked=t.Layout{..plain,palette:Some(json.boolean(false))};
    return fixture.scene(plain,0f64).fold(fn(out)=>read(out.palette,["palette"])==colors(),fn(e)=>false) &&
        fixture.scene(blocked,0f64).fold(fn(out)=>out.palette==None,fn(e)=>false);
}
fn test_nested_unchanged_arrays_and_explicit_null_keep_their_exact_layout()->Bool {
    let inner=json.object([f.pair("x",json.null()),f.pair("y",json.array([]))]);
    let raw=json.array([inner,json.array([inner]),json.boolean(false)]);
    return t.substitute(raw,[]).fold(fn(y)=>y==raw,fn(e)=>false);
}
