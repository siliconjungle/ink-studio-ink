module Studio.RenderMaterialPaletteTests;

import "std:json" as j;
import "render_material_fixture.ink" as f;
import "../src/render_material.ink" as mat;
import "../src/render_material_optics.ink" as optics;
import "../src/portauthor_document.ink" as d;

// Original MaterialControls.resolve, ee23e527. The builder's packed
// palette stores red first and can include a high alpha byte.
fn resolved(raw:j.Json,p:mat.Options)->j.Json {
    return mat.resolve(raw,p).fold(fn(x)=>x,fn(issue)=>j.null());
}
fn bad(raw:j.Json,p:mat.Options)->Bool {return mat.resolve(raw,p).fold(fn(x)=>false,fn(issue)=>true);}
fn rich()->j.Json {return resolved(f.rich(),mat.palette([0xff672301],true));}
fn profile(item:j.Json)->List<f64> {
    return optics.material(f.at(item,"optical")).fold(fn(s)=>optics.pack(s),fn(e)=>[]);
}
fn test_packed_numeric_albedo_wins_over_ramp_tail_and_ignores_the_alpha_byte()->Bool {
    let input=j.object([f.n("albedo","0"),f.member("r",f.pair("0","1")),f.member("controls",f.num("metalness","0.8"))]);
    let out=resolved(input,mat.palette([0xff672301,0xffffff],true));
    return f.tint(out)==[1f64/255f64,35f64/255f64,103f64/255f64] &&
        f.close(f.number(f.layer(out,"control-reflection"),"strength"),0.43865f64) &&
        f.close(f.number(f.spec(out),"strength"),0.60802f64);
}
fn test_byte_triples_report_fractional_channels_and_out_of_range_values()->Bool {
    let raw=j.object([f.member("r",f.pair("1","0")),f.member("controls",j.object([]))]);
    let palette=mat.Options{palette:[f.rgb("34","0.5","255")],packed:true};
    return f.tint(resolved(raw,palette))==[34f64/255f64,0.5f64/255f64,1f64] &&
        bad(raw,mat.Options{..palette,packed:false}) && bad(raw,mat.Options{..palette,palette:[f.rgb("0","0","256")]});
}
fn test_material_color_precedes_explicit_albedo_and_an_unresolved_slot_reuses_the_base()->Bool {
    let input=j.object([f.text("albedo","#ffffff"),f.member("controls",f.set("color",j.text("#1234fF")))]);
    let explicit=resolved(input,mat.palette([0xff0000],false));
    let fallback=f.set("materialBaseColor",f.rgb("0.3","0.4","1"));
    let next=j.object([f.n("albedo","32"),f.member("controls",j.object([])),f.member("surface",fallback)]);
    return f.tint(explicit)==[18f64/255f64,52f64/255f64,1f64] &&
        f.tint(resolved(next,mat.palette([0xffffff],false)))==[0.3f64,0.4f64,1f64];
}
fn test_the_minimum_width_and_both_specular_lobes_are_independent()->Bool {
    let out=rich();
    return f.channels(f.at(f.spec(out),"roughness"))==[0.001f64,0.75f64] && f.number(f.coat(out),"roughness")==0.001f64 &&
        f.close(f.number(f.spec(out),"strength"),0.34484027777777776f64) &&
        f.close(f.number(f.coat(out),"strength"),0.24827586206896549f64) &&
        f.channels(f.at(f.coat(out),"color"))==[250f64/255f64,43f64/255f64,148f64/255f64];
}
fn test_the_coated_conductor_has_a_distinct_diffuse_tint_and_directional_reflection()->Bool {
    let item=rich();
    let bounce=f.layer(item,"control-reflection");
    let sky=f.channels(f.at(bounce,"sky"));
    let lip=f.channels(f.at(bounce,"horizon"));
    let floor=f.channels(f.at(bounce,"ground"));
    return f.close(f.number(bounce,"f0"),0.26543209876543206f64) && f.close(f.number(bounce,"strength"),0.26090625f64) &&
        f.close(sky.at_or(0,0f64),0.4807843137254902f64) && f.close(lip.at_or(1,0f64),0.7554509803921569f64) &&
        f.close(floor.at_or(2,0f64),0.3001372549019608f64) &&
        f.channels(f.at(f.layer(item,"control-diffuse"),"color"))==[0.85f64,0.85f64,0.85f64];
}
fn test_the_authored_scale_and_scattering_are_combined_with_generated_coverage()->Bool {
    let item=rich();
    let p=profile(item);
    return length(p)==12 && p.take(2)==[1.2f64,2f64] && f.close(p.at_or(2,0f64),0.0672153635116598f64) &&
        p.drop(3).take(5)==[2f64,224f64/255f64,112f64/255f64,128f64/255f64,2.3f64] &&
        p.drop(8).take(3)==[186f64/255f64,219f64/255f64,237f64/255f64] && f.close(p.at_or(11,0f64),0.4f64);
}
fn test_overrides_keep_explicit_zero_opacity_and_scale_when_the_control_surface_is_recompiled()->Bool {
    let controls=j.object([f.n("transmission","0.7"),f.n("thickness","0.33"),f.n("ior","1.7")]);
    let override=j.object([f.n("coverage","0.6"),f.n("absorption","0.9"),f.member("depth",f.num("scale","0"))]);
    let raw=j.object([f.member("controls",controls),f.member("optical",override),f.n("a","0")]);
    let item=resolved(raw,mat.options());
    let after=resolved(d.overlay(item,[f.member("controls",f.thin())]),mat.options());
    let p=profile(after);
    return f.number(after,"a")==0f64 && p.at_or(0,0f64)==0.9f64 && p.at_or(7,1f64)==0f64 &&
        p.at_or(11,0f64)==0.6f64 && p.at_or(3,0f64)==0.0001f64 && f.close(p.at_or(2,0f64),0.04f64);
}
fn test_author_optical_profile_survives_when_the_conductor_cancels_automatic_transmission()->Bool {
    let raw=j.object([f.member("controls",f.metal()),f.member("optical",f.num("reflection","0.2"))]);
    return profile(resolved(raw,mat.options()))==[0f64,0f64,0.2f64,1f64,-1f64,-1f64,-1f64,1f64,1f64,1f64,1f64,0f64];
}
fn test_unit_ior_and_zero_metal_turn_off_reflection()->Bool {
    let input=f.set("controls",j.object([f.n("ior","1"),f.n("roughness","1")]));
    let item=resolved(input,mat.options());
    return f.number(f.layer(item,"control-reflection"),"strength")==0f64 && f.number(f.spec(item),"strength")==0f64 &&
        !d.has(item,"optical");
}
