module Studio.RenderSplatSettingsTests;

import "std:json" as j;
import "../src/render_splat_settings.ink" as s;
import "../src/render_splat_presets.ink" as presets;
import "render_splat_fixture.ink" as f;

fn capacity(name:String)->u32 {return f.plan(name).fold(fn(p)=>p.count,fn(e)=>0);}
fn test_all_four_presets_match_the_original_capacity_order()->Bool {
    return presets.presets()==["aurora","embers","dust-wall","wake"] && capacity("aurora")==401 &&
        capacity("embers")==109 && capacity("dust-wall")==181 && capacity("wake")==194;
}
fn test_unicode_identifiers_hash_the_original_utf16_code_units()->Bool {
    return s.idSeed("🌫️Mïst")==2812183162 && s.idSeed("test")==2949673445 && s.idSeed("dust")==3389733797;
}
fn bad(raw:j.Json)->Bool {return s.compile(raw).fold(fn(p)=>false,fn(e)=>true);}
fn rejected(member:j.Member)->Bool {return bad(f.raw([j.object([f.label("id","fresh"),member])]));}
fn test_bad_names_duplicate_ids_and_negative_ribbon_depth_are_rejected()->Bool {
    let a=f.testAsset(f.box(),f.noFade("1"),[]);
    return bad(f.raw([a,a])) && bad(f.raw([f.ribbon("-1")])) && bad(f.raw([f.preset("unknown")])) &&
        bad(f.raw([j.object([f.label("id"," 　")])]));
}
fn test_invalid_shapes_and_style_patches_cannot_produce_nan_particles()->Bool {
    let axis=f.item("axis",f.point("0"));
    let rgba=f.number("color","16777216");
    let tiny=f.number("size","0");
    let noPath=f.label("type","ribbon");
    let grain=f.item("emissive",j.number("1"));
    return rejected(f.item("style",j.object([axis]))) && rejected(f.item("style",j.object([rgba]))) &&
        rejected(f.item("style",j.object([tiny]))) && rejected(f.item("style",j.object([grain]))) &&
        rejected(f.item("shape",j.object([noPath]))) && rejected(f.number("seed","0.5"));
}
fn full(id:String)->j.Json {
    let clock=j.object(f.life("4095","1"));
    return j.object([f.label("id",id),f.item("life",clock)]);
}
fn test_per_field_and_scene_budgets_use_the_extra_recycled_slot()->Bool {
    let list=[full("a"),full("b"),full("c"),full("d")];
    let extra=j.object([f.label("id","e")]);
    let valid=s.compile(f.raw(list)).fold(fn(p)=>p.count==16384,fn(e)=>false);
    return valid && bad(f.raw(list.concat([extra]))) &&
        rejected(f.item("life",j.object([f.number("rate","4096")])));
}
fn total(a:s.Source,b:s.Source)->u32 {
    return s.settings(a,b).fold(fn(p)=>p.fold(fn(q)=>q.count,fn(unit)=>0),fn(e)=>99999);
}
fn test_true_uses_authored_false_disables_and_an_override_replaces_all_fields()->Bool {
    let a=s.Source.Document(f.raw([f.preset("embers")]));
    let b=s.Source.Document(f.raw([f.preset("wake")]));
    let yes=s.Source.Document(j.boolean(true));
    let no=s.Source.Document(j.boolean(false));
    let empty=s.Source.Document(j.null());
    return total(a,yes)==109 && total(a,empty)==109 && total(a,no)==0 && total(a,b)==194 && total(yes,b)==194 &&
        total(no,yes)==0 && total(yes,yes)==99999;
}
fn reused(p:s.Plan)->Bool {
    let source=s.Source.Compiled(p);
    let enabled=s.Source.Document(j.boolean(true));
    return s.settings(source,enabled)==Ok(Some(p)) && s.settings(enabled,source)==Ok(Some(p));
}
fn test_a_compiled_plan_is_accepted_as_both_authored_and_overridden_source()->Bool {
    return f.plan("aurora").fold(fn(p)=>reused(p),fn(e)=>false);
}
