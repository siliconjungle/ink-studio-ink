module Studio.RenderMaterialOpticsTests;

import "std:json" as j;
import "render_material_fixture.ink" as f;
import "../src/render_material_optics.ink" as optics;
import "../src/render_optical_frame.ink" as view;
import "../src/rig.ink" as r;
import "../src/splats_frames.ink" as posed;

// ee23e527 tests/unified-optical-materials.test.js:34 and the 12-word
// original frame with this profile, an empty slot and a thin clear slab.
fn green()->j.Json {
    return j.object([f.n("absorption","0.5"),f.n("scattering","0.25"),f.n("reflection","0.25"),
        f.text("scatteringColor","#00ff00"),f.text("reflectionColor","#0000ff"),f.member("depth",f.num("scale","2"))]);
}
fn thin()->j.Json {
    return j.object([f.n("coverage","0.3"),f.n("reflection","0.04"),f.member("depth",f.num("thickness","0.0001"))]);
}
fn packed(raw:j.Json)->List<f64> {return optics.material(raw).fold(fn(q)=>optics.pack(q),fn(issue)=>[]);}
fn rejected(raw:j.Json)->Bool {return optics.material(raw).fold(fn(q)=>false,fn(issue)=>true);}
fn test_optical_material_round_trips_one_profile_for_scattering_and_reflection()->Bool {
    let first=optics.material(green());
    let raw=first.fold(fn(q)=>optics.descriptor(q),fn(issue)=>j.null());
    return optics.material(raw)==first && packed(green())==[0.5f64,0.25f64,0.25f64,1f64,0f64,1f64,0f64,2f64,0f64,0f64,1f64,0f64];
}
fn test_negative_absorption_and_zero_depth_are_rejected()->Bool {
    let profile=optics.material(f.set("depth",f.num("thickness","0")));
    return profile==Err("Optical thickness must be between 0.0001 and 1024") &&
        optics.material(f.num("absorption","-1"))==Err("Absorption must be between 0 and 32") &&
        rejected(f.set("depth",f.num("scale","33"))) && rejected(f.num("scattering","33"));
}
fn test_profile_rejects_unknown_keys_and_unsafe_colors()->Bool {
    return rejected(f.num("roughness","0")) && rejected(f.set("depth",f.num("ior","1.4"))) &&
        rejected(f.set("reflectionColor",f.rgb("0","-1","1"))) && rejected(f.set("scatteringColor",j.text("#ff0")));
}
fn test_nullish_depth_defaults_and_absent_tint_do_not_turn_the_material_black()->Bool {
    let depth=j.object([f.member("scale",j.null()),f.member("thickness",j.null())]);
    let raw=j.object([f.member("coverage",j.null()),f.member("depth",depth)]);
    return packed(raw)==[0f64,0f64,0f64,1f64,-1f64,-1f64,-1f64,1f64,1f64,1f64,1f64,0f64] &&
        rejected(f.set("depth",j.null())) && rejected(f.set("reflection",j.null()));
}
fn camera(ortho:Bool)->view.Camera {
    return view.Camera{ortho:ortho,eye:r.point(1f64,0f64,1f64),viewZ:r.point(0f64,0f64,0.2f64)};
}
fn pose(i:u32)->view.Pose {
    let normal:Option<r.Point>=if i==0 {Some(r.identity().z)} else {None};
    return view.Pose{position:r.zero(),normal:normal};
}
fn baked(raw:Option<List<f32>>,lens:view.Camera,centers:Option<List<r.Point>>,reuse:u32)->Option<List<f32>> {
    return view.frame(raw,lens,fn(i)=>pose(i),centers,buffer_fill(reuse,-1.0));
}
fn run(ortho:Bool,points:Option<List<r.Point>>,capacity:u32)->List<f32> {
    let blank:List<f64>=buffer_fill(12,0f64).freeze();
    let data=packed(green()).concat(blank).concat(packed(thin())).map(fn(n)=>f32_from_f64(n));
    let rows=view.frame(Some(data),camera(ortho),fn(i)=>pose(i),points,buffer_fill(capacity,-1.0));
    return rows.fold(fn(a)=>a,fn(unit)=>[]);
}
fn test_oblique_perspective_returns_the_baked_opacity_and_reweighted_color_gains()->Bool {
    let rows=run(false,None,0);
    return length(rows)==36 && rows.take(4)==[0.9102888703346252,0.24119532108306885,0.27641403675079346,1.0];
}
fn test_orthographic_response_uses_the_view_column_and_preserves_tints_and_scale()->Bool {
    let rows=run(true,None,7);
    return rows.take(12)==[0.999721109867096,0.1680338978767395,0.4958983063697815,1.0,0.0,1.0,0.0,2.0,0.0,0.0,1.0,0.0];
}
fn test_moving_the_center_to_the_eye_reflects_at_grazing_incidence()->Bool {
    let rows=run(false,Some([camera(false).eye,r.zero(),r.zero()]),36);
    return rows.take(4)==[1.0,0.0,1.0,1.0];
}
fn test_recycled_rows_clear_holes_and_preserve_unlit_scattering_sentinels()->Bool {
    let rows=run(false,None,36);
    let empty:List<f32>=buffer_fill(12,0.0).freeze();
    return rows.drop(12).take(12)==empty && rows.drop(24)==[0.328000009059906,0.8780487775802612,0.12195121496915817,
        1.0,-1.0,-1.0,-1.0,1.0,1.0,1.0,1.0,0.0];
}
fn test_frame_reads_the_bound_surface_normal_from_the_rendered_world()->Bool {
    let data:List<f32>=buffer_fill(16,0.0).freeze();
    let world=posed.World{..posed.world(data),surfaceData:[1.0,0.0,0.0,1.0,0.0,0.0,0.0,0.0]};
    let rows=packed(green()).map(fn(t)=>f32_from_f64(t));
    let out=view.render(world,0f64,Some(rows),camera(false),None,Buffer.empty()).fold(fn(x)=>x,fn(unit)=>[]);
    return out.take(4)==[0.9102888703346252,0.24119532108306885,0.27641403675079346,1.0];
}
fn test_no_profile_has_no_frame_and_no_absorption_has_no_gain()->Bool {
    let rows=packed(j.object([])).map(fn(value)=>f32_from_f64(value));
    let result=baked(Some(rows),camera(false),None,0).fold(fn(a)=>a,fn(unit)=>[]);
    return result.take(4)==[0.0,0.0,0.0,1.0] && baked(None,camera(false),None,0)==None;
}
