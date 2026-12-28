module Studio.RenderMaterialControlsTests;

import "std:json" as j;
import "render_material_fixture.ink" as f;
import "../src/render_material_controls.ink" as mat;
import "../src/studio_linked.ink" as linked;

// ee23e527 tests/material-controls.test.js, descriptor and strict ranges.
fn roundTrip(raw:j.Json)->Bool {
    return mat.describe(raw).fold(fn(c)=>mat.describe(mat.descriptor(c))==Ok(c),fn(issue)=>false);
}
fn test_roughness_and_coating_survive_a_portable_descriptor_round_trip()->Bool {
    return roundTrip(f.sample()) && roundTrip(j.object([])) && roundTrip(f.metal());
}
fn test_fresnel_at_normal_incidence_uses_the_authored_index_ratio()->Bool {
    return f.close(linked.reflectance(1.5f64),0.04f64) && linked.reflectance(1f64)==0f64 &&
        f.close(linked.reflectance(4f64),0.36f64);
}
fn rejected(raw:j.Json)->Bool {return mat.describe(raw).fold(fn(c)=>false,fn(issue)=>true);}
fn test_the_bad_roughness_and_optics_inputs_are_rejected()->Bool {
    return rejected(f.num("metallic","1")) && rejected(f.num("roughness","-1")) &&
        rejected(f.set("roughness",j.array([j.number("0.1")]))) && rejected(f.set("roughness",f.pair("0","NaN"))) &&
        rejected(f.num("metalness","2")) && rejected(f.num("ior","0.9")) && rejected(f.num("transmission","1e500")) &&
        rejected(f.num("thickness","0")) && rejected(f.num("absorption","-1")) &&
        rejected(f.set("coating",f.num("weight","2"))) && rejected(f.set("color",f.rgb("1","0","2")));
}
fn test_boundaries_and_zero_width_lobe_are_valid_authored_values()->Bool {
    let high=j.object([f.member("roughness",f.pair("0","1")),f.n("ior","4"),f.n("absorption","32"),f.n("thickness","1024")]);
    return roundTrip(high) && roundTrip(f.thin()) && rejected(f.num("thickness","0.00009999")) &&
        rejected(f.num("ior","4.00001")) && rejected(f.num("absorption","32.01"));
}
fn test_nullish_defaults_are_confined_to_individual_coat_fields()->Bool {
    let nulls=j.object([f.member("weight",j.null()),f.member("ior",j.null()),f.member("color",j.null())]);
    let expected=mat.describe(f.num("coating","1"));
    return mat.describe(f.set("coating",nulls))==expected && mat.describe(f.set("coating",j.object([])))==expected &&
        rejected(f.set("coating",j.null())) && rejected(f.set("ior",j.null())) && rejected(f.set("coating",j.boolean(true)));
}
fn correct(c:mat.Controls)->Bool {
    return c.roughness.paired && c.roughness.along==0.1f64 && c.roughness.across==0.7f64 &&
        c.metalness==0.6f64 && c.ior==1.7f64 && c.coating.weight==0.8f64 && c.coating.roughness==0.12f64 &&
        c.coating.color==[1f64,0.8f64,136f64/255f64];
}
fn test_the_white_to_amber_coat_keeps_along_and_across_independent()->Bool {
    return mat.describe(f.sample()).fold(fn(c)=>correct(c),fn(issue)=>false) &&
        rejected(f.set("color",j.text("#abc"))) && rejected(f.set("color",j.text("#ffccg8")));
}
fn test_apply_promotes_a_ramp_without_mutating_or_replacing_the_base_controls()->Bool {
    let raw=f.pair("2","5");
    let result=mat.apply(raw,f.sample()).fold(fn(a)=>a,fn(issue)=>j.null());
    return f.at(result,"r")==raw && mat.describe(f.at(result,"controls"))==mat.describe(f.sample()) &&
        mat.apply(j.number("1"),j.object([])).fold(fn(a)=>false,fn(issue)=>true);
}
fn test_applying_controls_preserves_surface_overrides_and_replaces_existing_controls()->Bool {
    let base=f.conductor();
    let a=mat.apply(base,f.sample()).fold(fn(x)=>x,fn(issue)=>j.null());
    let b=mat.apply(a,f.metal()).fold(fn(x)=>x,fn(issue)=>j.null());
    return f.at(a,"surface")==f.at(base,"surface") && f.at(b,"surface")==f.at(base,"surface") &&
        mat.describe(f.at(a,"controls"))==mat.describe(f.sample()) && mat.describe(f.at(b,"controls"))==mat.describe(f.metal());
}
