module Studio.RenderMaterialBindingsTests;

import "std:json" as j;
import "render_material_fixture.ink" as f;
import "../src/render_material_bindings.ink" as live;
import "../src/render_material.ink" as mat;
import "../src/render_optical_frame.ink" as view;
import "../src/splats_frames.ink" as posed;
import "../src/surface_look.ink" as look;
import "../src/rig.ink" as r;

// ee23e527 tests/material-controls.test.js, sculptScene() at resolution
// .11. The two balls produced two contiguous runs of 487 carrier splats.
// Recreate the entire binding and optical columns. Keep geometry only for
// the first slot, the single position sampled by the camera fixture.
fn row()->List<f32> {
    return [-0.7615692615509033,0.5987679958343506,0.0,2.5999999046325684,0.0025523160584270954,
        -0.00010848776582861319,-0.000001086957354345941,11899975.0,0.0010971907759085298,
        -0.000014659742191724945,0.0025602132081985474,0.0,0.0,0.0,0.0,0.0];
}
fn first()->List<f32> {
    return [1.0,0.07393907755613327,0.9972127079963684,0.009991244412958622,0.6170193552970886,0.0,0.0,0.0];
}
fn profile(coverage:f32)->List<f32> {
    return [0.0,0.0,0.03999999910593033,0.10000000149011612,-1.0,-1.0,-1.0,1.0,1.0,1.0,1.0,coverage];
}
fn original(blue:u32,n:u32)->List<f32> {
    let glass=profile(0.4000000059604645);
    let rows:Buffer<f32>=buffer_fill(n*12,0.0);
    let out=repeat_until(blue*12,rows,fn(a)=>false,fn(i)=>fn(a)=>a.set(i,glass.at_or(rem_or(i,12,0),0.0)));
    return out.freeze();
}
fn geometry(blue:u32,n:u32)->posed.World {
    let tail:List<f32>=buffer_fill((n-1)*16,0.0).freeze();
    let start:Buffer<f32>=buffer_fill(n*8,0.0);
    let slots=repeat_until(n,start,fn(a)=>false,fn(i)=>fn(a)=>a.set(i*8,if i<blue {1.0} else {2.0}));
    let surface=first().concat(slots.freeze().drop(8));
    return posed.World{..posed.world(row().concat(tail)),surfaceData:surface};
}
fn surface(raw:j.Json)->look.Surface {
    let doc=mat.resolve(raw,mat.options()).fold(fn(a)=>a,fn(e)=>j.null());
    return look.Surface{settings:f.at(doc,"surface"),facingRamp:Some(j.text("retained"))};
}
fn material(paint:String,control:j.Json)->look.Surface {
    return surface(j.object([f.text("albedo",paint),f.member("controls",control)]));
}
fn scene(blue:u32,n:u32)->live.World {
    let glass=j.object([f.n("roughness","0.2"),f.n("transmission","0.6")]);
    let surfaces=[material("#add4df",glass),material("#f8cc86",f.num("roughness","0.7"))];
    return live.World{..live.world(geometry(blue,n),surfaces),opticalSplats:Some(original(blue,n)),animRows:Some([0,0])};
}
fn patch()->j.Json {
    let coating=j.object([f.n("weight","0.8"),f.n("roughness","0.09")]);
    return j.object([f.n("metalness","0.3"),f.member("coating",coating)]);
}
fn profiles(s:live.World)->List<f32> {return s.opticalSplats.fold(fn(a)=>a,fn(unit)=>[]);}
fn settings(w:live.World,i:u32)->j.Json {
    return w.surfaces.at_or(i,look.Surface{settings:j.null(),facingRamp:None}).settings;
}
fn current(w:live.World,i:u32)->j.Json {return f.at(settings(w,i),"materialControls");}
fn edited(w:live.World,id:u32,raw:j.Json,replace:Bool)->live.World {
    return live.update(w,id,raw,replace).fold(fn(receipt)=>receipt.world,fn(issue)=>w);
}
fn changed(w:live.World)->live.World {return edited(w,1,patch(),false);}
fn test_both_sculpted_binding_runs_keep_their_geometry_and_only_the_first_page_is_dirtied()->Bool {
    let before=scene(487,974);
    let q=live.update(before,1,patch(),false);
    let after=q.fold(fn(receipt)=>receipt.world,fn(issue)=>before);
    return q.fold(fn(receipt)=>receipt.count,fn(issue)=>0)==487 && after.geometry.data==before.geometry.data &&
        after.geometry.surfaceData==before.geometry.surfaceData && after.animRows==Some([1,0]) && after.materialRevision==1 &&
        settings(after,1)==settings(before,1) && profiles(after).drop(487*12)==profiles(before).drop(487*12) &&
        profiles(after).drop(486*12).take(12)==profile(0.5799999833106995);
}
fn test_a_live_edit_preserves_roughness_and_regenerates_the_clear_coat()->Bool {
    let after=changed(scene(1,2));
    let coat=f.at(f.at(settings(after,0),"layers"),"control-coating");
    return f.number(current(after,0),"roughness")==0.2f64 && f.close(f.number(coat,"strength"),0.15496f64) &&
        f.number(coat,"roughness")==0.09f64 && profiles(after).take(12)==profile(0.5799999833106995);
}
fn test_switching_off_the_only_glass_carrier_removes_the_profile_but_keeps_geometry()->Bool {
    let before=scene(1,2);
    let after=edited(changed(before),1,f.num("transmission","0"),false);
    return after.materialRevision==2 && after.opticalSplats==None && after.geometry==before.geometry;
}
fn observed(w:live.World)->List<f32> {
    let camera=view.Camera{eye:r.point(0f64,0f64,4f64),viewZ:r.identity().z,ortho:false};
    return live.render(w,0f64,camera,None,Buffer.empty()).fold(fn(a)=>a,fn(unit)=>[]).take(4);
}
fn test_the_camera_sees_the_new_slab_on_the_same_bound_normal()->Bool {
    let before=scene(1,1);
    return observed(before)==[0.7250693440437317,0.25278565287590027,0.7472143769264221,1.0] &&
        observed(changed(before))==[0.8075485229492188,0.3291025757789612,0.6708974242210388,1.0];
}
fn failed(w:live.World,id:u32,raw:j.Json)->Bool {
    return live.update(w,id,raw,false).fold(fn(receipt)=>false,fn(issue)=>true);
}
fn test_invalid_patch_or_missing_carrier_fails_before_publication()->Bool {
    let w=changed(scene(1,1));
    return failed(w,1,f.num("ior","-1")) && failed(w,2,patch()) && failed(w,0,patch()) && failed(w,3,patch()) &&
        failed(w,1,f.num("metallic","1")) && w.materialRevision==1 && profiles(w)==profile(0.5799999833106995);
}
fn test_patch_merges_coating_fields_while_replace_starts_a_new_descriptor()->Bool {
    let w=changed(scene(1,1));
    let patchCoat=f.set("coating",f.set("color",j.text("#00ff40")));
    let layers=edited(w,1,patchCoat,false);
    let reset=edited(w,1,patchCoat,true);
    return f.number(f.at(current(layers,0),"coating"),"weight")==0.8f64 &&
        f.number(f.at(current(layers,0),"coating"),"roughness")==0.09f64 &&
        f.number(f.at(current(reset,0),"coating"),"weight")==1f64 && f.number(current(reset,0),"roughness")==0.45f64 &&
        reset.opticalSplats==None && layers.opticalSplats==w.opticalSplats;
}
fn test_turning_on_a_second_material_allocates_rows_and_preserves_them_through_a_neighbor_edit()->Bool {
    let dry=edited(scene(1,2),1,f.num("transmission","0"),false);
    let on=edited(dry,2,f.num("transmission","0.75"),false);
    let again=edited(on,1,f.num("roughness","0.1"),false);
    return dry.opticalSplats==None && profiles(on).drop(12)==profile(0.25) && again.opticalSplats==on.opticalSplats &&
        settings(again,1)==settings(on,1) && again.materialRevision==3;
}

fn test_surface_and_optical_overrides_survive_disabling_only_automatic_transmission()->Bool {
    let old=j.object([f.n("transmission","0.8"),f.n("thickness","2")]);
    let custom=j.object([f.n("scattering","0.42"),f.member("depth",f.num("scale","0.75"))]);
    let sheen=j.object([f.text("type","sheen"),f.n("strength","0.9")]);
    let named=f.set("layers",f.set("silk",sheen));
    let controlled=surface(j.object([f.member("controls",old),f.member("surface",named),f.member("optical",custom)]));
    let start=live.world(geometry(1,1),[controlled]);
    let after=edited(start,1,f.num("transmission","0"),false);
    return profiles(after)==[0.0,0.41999998688697815,0.0,1.0,-1.0,-1.0,-1.0,0.75,1.0,1.0,1.0,0.0] &&
        f.at(f.at(settings(after,0),"layers"),"silk")==sheen && after.animRows==None;
}
fn test_second_carrier_group_marks_both_animation_pages_without_resetting_existing_dirty_rows()->Bool {
    let w=scene(1,513);
    let start=live.World{..w,animRows:Some([0,0,1])};
    let next=edited(start,2,f.num("metalness","0.25"),false);
    return next.animRows==Some([1,1,1]) && settings(next,0)==settings(w,0) && next.opticalSplats==w.opticalSplats;
}
fn test_uncontrolled_material_and_truncated_geometry_do_not_receive_live_edits()->Bool {
    let w=scene(1,1);
    let loose=look.Surface{settings:f.conductor(),facingRamp:None};
    let malformed=live.World{..w,count:2};
    let missing=live.World{..w,surfaces:[loose]};
    return failed(malformed,1,patch()) && failed(missing,1,patch()) && failed(live.World{..w,opticalSplats:Some([])},1,patch());
}
