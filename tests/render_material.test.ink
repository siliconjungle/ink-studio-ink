module Studio.RenderMaterialTests;

import "std:json" as j;
import "render_material_fixture.ink" as f;
import "../src/render_material_controls.ink" as c;
import "../src/render_material.ink" as mat;
import "../src/render_material_optics.ink" as optics;
import "../src/render_optical_frame.ink" as view;
import "../src/rig.ink" as r;
import "../src/portauthor_document.ink" as d;

// ee23e527 tests/material-controls.test.js:30,48. Test the public
// descriptor-to-material calls as well as the resulting packed slab.
fn base()->j.Json {
    return c.apply(f.conductor(),f.metal()).fold(fn(x)=>x,fn(issue)=>j.null());
}
fn conductor()->j.Json {
    return mat.resolve(base(),mat.palette([0xc0772a],false)).fold(fn(x)=>x,fn(issue)=>j.null());
}
fn test_an_opaque_conductor_uses_the_palette_end_and_keeps_authored_silk()->Bool {
    let s=conductor();
    let color=f.channels(f.at(f.spec(s),"color"));
    return !d.has(s,"optical") && f.layer(s,"silk")==f.silk() && length(color)==3 &&
        f.close(color.at_or(0,0f64),192f64/255f64) && f.close(color.at_or(1,0f64),119f64/255f64) &&
        f.close(color.at_or(2,0f64),42f64/255f64);
}
fn test_conductor_model_exports_mean_roughness_and_metallic_channels()->Bool {
    let model=f.at(conductor(),"model");
    return f.close(f.number(model,"roughness"),0.38f64) && f.number(model,"metallic")==1f64;
}
fn test_inspecting_a_resolved_conductor_suppresses_transmission_and_retains_the_layer_map()->Bool {
    let item=conductor();
    let info=mat.inspect(item,mat.options());
    return info.fold(fn(a)=>a.effectiveTransmission,fn(issue)=> -1f64)==0f64 &&
        info.fold(fn(a)=>a.layers,fn(issue)=>j.null())==f.at(f.at(item,"surface"),"layers");
}
fn test_replacing_the_controls_preserves_the_old_overrides_and_color_without_a_palette()->Bool {
    let before=conductor();
    let patch=j.object([f.n("roughness","0.8"),f.n("metalness","0")]);
    let input=d.overlay(before,[f.member("controls",patch)]);
    let after=mat.resolve(input,mat.options()).fold(fn(x)=>x,fn(issue)=>j.null());
    return f.channels(f.at(f.spec(after),"roughness"))==[0.8f64,0.8f64] &&
        f.layer(after,"silk")==f.silk() && f.tint(before)==f.tint(after) &&
        f.channels(f.at(f.spec(after),"color"))==[1f64,1f64,1f64];
}
fn test_inspect_accepts_a_plain_control_descriptor_and_reports_unmixed_fresnel()->Bool {
    let info=mat.inspect(f.thin(),mat.options());
    let f0=info.fold(fn(q)=>q.dielectricF0,fn(issue)=> -1f64);
    return f.close(f0,0.04f64) && info.fold(fn(q)=>q.effectiveTransmission,fn(issue)=> -1f64)==0.7f64;
}
fn glass()->j.Json {
    let raw=f.set("controls",f.thin());
    return mat.resolve(raw,mat.options()).fold(fn(x)=>x,fn(issue)=>j.null());
}
fn test_thin_glass_uses_intrinsic_slab_coverage_instead_of_fake_absorption()->Bool {
    let m=glass();
    let optical=f.at(m,"optical");
    return f.close(f.number(optical,"coverage"),0.3f64) && f.number(optical,"absorption")==0f64 &&
        f.number(f.at(optical,"depth"),"thickness")==0.0001f64 && f.number(m,"a")==2.6f64;
}
fn facing()->view.Pose {
    return view.Pose{normal:Some(r.identity().z),position:r.zero()};
}
fn test_the_final_thin_slab_frame_has_the_expected_opacity_and_normalized_return()->Bool {
    let slab=optics.material(f.at(glass(),"optical"));
    let rows=slab.fold(fn(q)=>optics.pack(q),fn(issue)=>[]).map(fn(x)=>f32_from_f64(x));
    let camera=view.Camera{eye:r.point(0f64,0f64,4f64),ortho:false,viewZ:r.identity().z};
    let output=view.frame(Some(rows),camera,fn(i)=>facing(),None,Buffer.empty()).fold(fn(a)=>a,fn(unit)=>[]);
    return output.at_or(0,0.0)==0.328000009059906 &&
        output.at_or(1,0.0)+output.at_or(2,0.0)==1.0;
}
fn test_top_materials_are_resolved_inside_out_without_promoting_a_plain_outer_layer()->Bool {
    let plain=f.set("top",f.set("top",base()));
    let outer=mat.resolve(plain,mat.palette([0xc0772a],false)).fold(fn(a)=>a,fn(e)=>j.null());
    return !d.has(outer,"model") && !d.has(f.at(outer,"top"),"surface") &&
        f.at(f.at(outer,"top"),"top")==conductor() && mat.resolve(j.text("wood"),mat.options())==Ok(j.text("wood"));
}
fn test_bad_inner_controls_abort_resolution_and_inspection()->Bool {
    let raw=j.object([f.member("top",f.set("controls",f.num("ior","0.9"))),f.member("controls",f.sample())]);
    return mat.resolve(raw,mat.options()).fold(fn(a)=>false,fn(issue)=>true) &&
        mat.inspect(raw,mat.options()).fold(fn(a)=>false,fn(issue)=>true);
}
fn test_named_override_changes_one_coefficient_without_erasing_the_rest_of_the_finish()->Bool {
    let surface=f.set("layers",f.set("control-specular",f.num("strength","0.99")));
    let raw=j.object([f.member("controls",f.metal()),f.member("surface",surface),f.member("model",f.num("normalScale","0.1"))]);
    let m=mat.resolve(raw,mat.options()).fold(fn(a)=>a,fn(e)=>j.null());
    return f.number(f.spec(m),"strength")==0.99f64 && f.channels(f.at(f.spec(m),"roughness"))==[0.12f64,0.64f64] &&
        f.number(f.at(m,"model"),"normalScale")==0.1f64 && f.at(f.at(m,"surface"),"materialOverrides")==surface;
}
