module Studio.ShadeShadowTests;

import "../src/rig.ink" as r;
import "../src/splats_frames.ink" as frames;
import "../src/render_shadow_art.ink" as art;
import "../src/render_stage_select.ink" as targets;
import "../src/shade_pbr.ink" as pbr;
import "../src/shade_lighting.ink" as light;
import "../src/shade_frames.ink" as carriers;
import "../src/shade_depth.ink" as depth;
import "../src/shade_shadow_mesh.ink" as mesh;
import "../src/shade_cutouts.ink" as cutouts;
import "../src/shade_strands.ink" as curves;
import "../src/shade_shadows.ink" as shadows;
import "../src/shade_shadow_pack.ink" as pack;
import "shade_shadow_fixture.ink" as f;
import "shade_pbr_fixture.ink" as check;

fn scene(rows:List<f32>)->shadows.World {
    return shadows.world(carriers.world(frames.world(rows)));
}
fn small()->pbr.Plan {
    let sun=pbr.Light{..f.sun(),mapSize:32};
    return pbr.Plan{..f.recipe(),lights:[sun]};
}
fn inactive()->shadows.Options {return shadows.Options{..shadows.options(),enabled:false};}
fn unpack(value:Result<Option<depth.Shadows>,String>)->depth.Shadows {
    let empty=depth.settings([],None,0f64,None);
    return value.fold(fn(q)=>q.fold(fn(p)=>p,fn(unit)=>empty),fn(e)=>empty);
}
fn test_no_plan_disabled_or_no_shadowing_lights_skip_invalid_art_and_masks()->Bool {
    let p=small();
    let dark=pbr.Plan{..p,lights:[pbr.Light{..f.sun(),shadows:false}]};
    let invalid=art.Settings{..art.defaults(),ramp:Some([0.9f64,0.1f64])};
    let bad=cutouts.Face{..f.face(false),first:2};
    let w=shadows.World{..scene([]),shadowArt:Some(invalid),cutouts:f.source(f.layer(),[bad])};
    let settings=shadows.Options{..shadows.options(),shadowArt:Some(art.defaults())};
    let base=frames.world([]);
    let active=shadows.prepare(Some(p),w,fn(i)=>frames.sample(base,0f64,i),shadows.options());
    let custom=shadows.prepare(Some(p),w,fn(i)=>frames.sample(base,0f64,i),settings);
    return shadows.prepare(None,w,fn(i)=>frames.sample(base,0f64,i),shadows.options())==Ok(None) &&
        shadows.prepare(Some(p),w,fn(i)=>frames.sample(base,0f64,i),inactive())==Ok(None) &&
        shadows.prepare(Some(dark),w,fn(i)=>frames.sample(base,0f64,i),shadows.options())==Ok(None) &&
        active==Err("Expected 2 to 16 increasing shadow gains in 0..1 ending at 1") &&
        custom==Err("Invalid painted shadow face vertex range");
}
fn excluded()->shadows.World {
    let a=buffer(f.disk()).set(1,-30.0001).freeze();
    let b=buffer(f.disk()).set(3,0.999).freeze();
    let c=buffer(f.disk()).set(11,16.0).freeze();
    let d=buffer(f.disk()).set(11,63.5).freeze();
    let e=buffer(f.disk()).set(11,256.0).freeze();
    let data=a.concat(b).concat(c).concat(d).concat(e).concat(f.strand()).concat(f.disk()).concat(f.disk());
    let veto=art.Target{..art.target(),castsShadow:false};
    let meta=art.Metadata{..art.unnamed(),targetIds:[0,0,0,0,0,0,0,1],targets:[art.target(),veto]};
    let rows=carriers.World{..carriers.world(frames.world(data)),targets:targets.selection(meta)};
    return shadows.World{..shadows.world(rows),back:[6,6]};
}
fn test_pose_selection_obeys_back_flags_alpha_curve_bits_and_metadata_veto()->Bool {
    let plan:Option<pbr.Plan>=Some(small());
    let w=excluded();
    let base=w.geometry.splats;
    let ignored=shadows.prepare(plan,w,fn(i)=>frames.sample(base,0f64,i),shadows.options());
    let on=shadows.World{..w,curves:curves.Source{..curves.empty(),shadows:[0,0,0,0,0,3]}};
    let opts=shadows.Options{..shadows.options(),curveMode:"splats"};
    let active=shadows.prepare(plan,on,fn(i)=>frames.sample(base,0f64,i),shadows.options());
    let boundary=frames.World{..base,data:buffer(base.data).set(1,-30.0).freeze()};
    let limit=shadows.prepare(plan,w,fn(i)=>frames.sample(boundary,0f64,i),shadows.options());
    return ignored==Ok(None) && length(unpack(active).depths)==1 && length(unpack(limit).depths)==1 &&
        shadows.prepare(plan,on,fn(i)=>frames.sample(base,0f64,i),opts)==Ok(None);
}
fn subject()->Option<pbr.Chart> {return Some(check.chart("plate","alloy","","plate"));}
fn plate(plan:pbr.Plan,map:depth.Shadows)->u32 {
    let copper=r.point(201f64/255f64,128f64/255f64,68f64/255f64);
    let front=r.identity().z;
    let sample=light.sample(copper,f.center(),front,front);
    let q=light.Sample{..sample,receiveShadow:depth.receivesSurface(map,subject())};
    let output=light.shade(plan,pbr.surface(plan,subject()),q,fn(i,at,n)=>depth.visibility(map,i,at,n));
    return check.hex(output.color);
}
fn withStrand(optics:f32)->shadows.World {
    let source=curves.Source{..curves.empty(),shadows:[0,0,1],optics:[0.0,0.0,optics]};
    return shadows.World{..shadows.world(f.world(f.strand())),curves:source};
}
fn test_painted_cutout_shell_finite_curve_and_splat_change_the_original_plate()->Bool {
    let p=f.recipe();
    let w=shadows.world(f.world([]));
    let layers=w.geometry.splats;
    let mask=shadows.World{..w,cutouts:f.cutout(false)};
    let volume=shadows.World{..w,cutouts:f.cutout(true)};
    let strand=withStrand(0.0);
    let disk=shadows.world(f.world(f.disk()));
    let opts=shadows.options();
    let off=shadows.prepare(Some(p),w,fn(i)=>frames.sample(layers,0f64,i),inactive());
    let a=shadows.prepare(Some(p),mask,fn(i)=>frames.sample(layers,0f64,i),opts);
    let b=shadows.prepare(Some(p),volume,fn(i)=>frames.sample(layers,0f64,i),opts);
    let c=shadows.prepare(Some(p),strand,fn(i)=>frames.sample(strand.geometry.splats,0f64,i),opts);
    let d=shadows.prepare(Some(p),disk,fn(i)=>frames.sample(disk.geometry.splats,0f64,i),opts);
    let clear=plate(p,unpack(off));
    let cutout=plate(p,unpack(a));
    let shell=plate(p,unpack(b));
    let curve=plate(p,unpack(c));
    let splat=plate(p,unpack(d));
    return cutout!=clear && shell!=clear && curve!=clear && splat!=clear && off==Ok(None) && clear==0xfff3ce &&
        cutout==0x264065 && shell==cutout && curve==cutout && splat==cutout;
}
fn matte()->pbr.Plan {
    return check.load("{\"materials\":{\"alloy\":{\"roughness\":0.56,\"metalness\":1,\"lightingRamp\":{\"stops\":[[0,\"#264065\"],[0.2,\"#579884\"],[0.68,\"#c59456\"]],\"interpolation\":\"step\"},\"highlight\":false}},\"bindings\":[{\"select\":{\"material\":\"alloy\"},\"material\":\"alloy\"}],\"environment\":{\"intensity\":0},\"lights\":[{\"direction\":[0,0.7,1],\"intensity\":2.3,\"shadows\":true,\"mapSize\":128,\"filter\":0}]}");
}
fn transmission(d:depth.Depth)->Bool {
    let g=d.grid;
    return g.width==127 && g.height==19 && check.close(g.texel,0.05528455345377322f64) &&
        check.close(g.minU,-3.510569144314599f64) && check.close(g.minV,-0.510569106801604f64) &&
        length(d.stacks)>0 && length(d.lookup)==2413;
}
fn test_translucent_strand_drives_the_middle_shadow_swatch_and_packs_every_fragment()->Bool {
    let p=matte();
    let w=withStrand(1.55);
    let map=unpack(shadows.prepare(Some(p),w,fn(i)=>frames.sample(w.geometry.splats,0f64,i),shadows.options()));
    let first=map.depths.at_or(0,None);
    let visible=depth.visibility(map,0,f.center(),r.identity().z);
    let packed=pack.pack(Some(map),9f64);
    let count=first.fold(fn(d)=>length(d.stacks),fn(e)=>0);
    return first.fold(fn(d)=>transmission(d),fn(e)=>false) && check.close(visible,0.5499999523162842f64) &&
        plate(p,map)==0x579884 && length(packed.rows)==2*2416+8*count &&
        packed.uniforms.u_pbrShadow.at_or(14,0.0)==614.0;
}
fn blocker(lift:f64)->mesh.Layer {
    // The blocker in the posed-mesh fixture is uniformly opaque.
    let lo=f32_from_f64(0.27f64+lift);
    let hi=f32_from_f64(1.07f64+lift);
    let a=[-3.0,lo,0.9,0.0,1.0];
    let b=[3.0,lo,0.9,1.0,1.0];
    let c=[3.0,hi,0.9,1.0,0.0];
    let d=[-3.0,hi,0.9,0.0,0.0];
    let vertices=a.concat(b).concat(c).concat(a).concat(c).concat(d);
    let layer=mesh.layer(vertices,[22,36,48,255],1,1);
    let chart=mesh.Chart{first:0,end:6,value:check.chart("blocker","blocker","","")};
    return mesh.Layer{..layer,charts:[chart]};
}
fn select(id:String)->art.Rule {return art.Rule{fields:[art.text("object",id)]};}
fn include(id:String)->art.Mask {return art.Mask{include:Some([select(id)]),exclude:None};}
fn casting()->art.Settings {return art.Settings{..art.defaults(),cast:Some(include("blocker"))};}
fn meshOptions(lift:f64)->shadows.Options {
    return shadows.Options{..shadows.options(),shadowArt:Some(casting()),layers:[blocker(lift)]};
}
fn fill()->pbr.Light {
    let n=pbr.unit(r.point(0f64,-0.15f64,1f64),r.zero());
    return pbr.Light{..f.sun(),direction:n,color:r.point(0.38f64,0.38f64,0.38f64),rampIntensity:0.38f64};
}
fn test_posed_mesh_filters_by_object_and_preserves_the_fill_light()->Bool {
    let p=f.recipe();
    let base=f.world([]);
    let w=shadows.world(base);
    let main=meshOptions(0f64);
    let up=meshOptions(1.2f64);
    let pair=pbr.Plan{..p,lights:p.lights.concat([fill()])};
    let fillOnly=pbr.Plan{..p,lights:[fill()]};
    let blocked=unpack(shadows.prepare(Some(p),w,fn(i)=>frames.sample(base.splats,0f64,i),main));
    let filled=unpack(shadows.prepare(Some(pair),w,fn(i)=>frames.sample(base.splats,0f64,i),main));
    let other=unpack(shadows.prepare(Some(fillOnly),w,fn(i)=>frames.sample(base.splats,0f64,i),main));
    let moved=unpack(shadows.prepare(Some(p),w,fn(i)=>frames.sample(base.splats,0f64,i),up));
    let n=r.identity().z;
    return length(filled.depths)==2 && depth.visibility(filled,0,f.center(),n)==0f64 &&
        depth.visibility(filled,1,f.center(),n)==1f64 && plate(pair,filled)==plate(fillOnly,other) &&
        plate(p,blocked)==0x264065 && depth.visibility(moved,0,f.center(),n)==1f64 &&
        plate(p,moved)==0xfff3ce && length(moved.depths)==1;
}
fn receivers()->shadows.World {
    let meta=art.Metadata{..art.unnamed(),objects:[art.Label.Text(""),art.Label.Text("plate")],objectIds:[1,0]};
    let rows=carriers.World{..f.world([]),targets:targets.selection(meta)};
    let mask=art.Mask{include:None,exclude:Some([select("plate")])};
    let controls=art.Settings{..casting(),receive:Some(mask)};
    return shadows.World{..shadows.world(rows),shadowArt:Some(controls)};
}
fn test_receive_masks_are_independent_of_caster_masks_on_both_splats_and_charts()->Bool {
    let p=f.recipe();
    let w=receivers();
    let base=w.geometry.splats;
    let opts=shadows.Options{..shadows.options(),layers:[blocker(0f64)]};
    let map=unpack(shadows.prepare(Some(p),w,fn(i)=>frames.sample(base,0f64,i),opts));
    let texel=check.chart("texels","texel","","");
    let castNone=art.Settings{..art.defaults(),cast:Some(art.Mask{..art.mask(),include:Some([])})};
    let skip=shadows.Options{..opts,shadowArt:Some(castNone)};
    let clear=shadows.Options{..opts,shadowArt:Some(art.defaults())};
    let unrestricted=unpack(shadows.prepare(Some(p),w,fn(i)=>frames.sample(base,0f64,i),clear));
    return !depth.receives(map,0) && depth.receives(map,1) && !depth.receivesSurface(map,subject()) &&
        depth.receivesSurface(map,Some(texel)) && depth.visibility(map,0,f.center(),r.identity().z)==0f64 &&
        plate(p,map)==0xfff3ce && plate(p,unrestricted)==0x264065 && depth.receives(unrestricted,0) &&
        shadows.prepare(Some(p),w,fn(i)=>frames.sample(base,0f64,i),skip)==Ok(None);
}
fn test_small_shadow_threshold_is_strict_and_null_light_slots_do_not_shift()->Bool {
    let p=pbr.Plan{..f.recipe(),lights:[pbr.Light{..f.sun(),shadows:false},f.sun()]};
    let w=scene([]);
    let smallArt=art.Detail{..art.detail(4f64),strength:0.5f64,ramp:Some([0.25f64,0.6f64,1f64])};
    let settings=art.Settings{..casting(),ramp:Some([0.1f64,0.9f64,1f64]),small:Some(smallArt)};
    let edge=shadows.Options{..meshOptions(0f64),shadowArt:Some(settings),footprint:0.25f64};
    let far=shadows.Options{..edge,footprint:0.250001f64};
    let base=w.geometry.splats;
    let full=unpack(shadows.prepare(Some(p),w,fn(i)=>frames.sample(base,0f64,i),edge));
    let reduced=unpack(shadows.prepare(Some(p),w,fn(i)=>frames.sample(base,0f64,i),far));
    let n=r.identity().z;
    return length(full.depths)==2 && full.depths.at_or(0,None)==None && !full.coarse && reduced.coarse &&
        full.strength==1f64 && reduced.strength==0.5f64 && full.ramp==[0.1f64,0.9f64,1f64] &&
        reduced.ramp==[0.25f64,0.6f64,1f64] && depth.visibility(reduced,0,f.center(),n)==1f64 &&
        depth.visibility(full,1,f.center(),n)==0.1f64 && depth.visibility(reduced,1,f.center(),n)==0.625f64;
}
fn test_max_map_size_and_filter_keep_guard_texels_on_a_thin_single_triangle()->Bool {
    let sun=pbr.Light{..f.sun(),direction:r.identity().z,mapSize:1024,filter:2};
    let p=pbr.Plan{..f.recipe(),lights:[sun]};
    let flat=mesh.layer([0.0,0.0,0.5,0.0,0.0,1.0,0.0,0.5,0.0,0.0,0.0,0.001,0.5,0.0,0.0],[255,255,255,255],1,1);
    let w=scene([]);
    let opts=shadows.Options{..shadows.options(),layers:[flat]};
    let map=unpack(shadows.prepare(Some(p),w,fn(i)=>frames.sample(w.geometry.splats,0f64,i),opts));
    let first=map.depths.at_or(0,None);
    // With this span the rounded reciprocal is slightly above 1015.
    // The original Math.ceil retains the last column before the guard.
    return first.fold(fn(d)=>d.grid.filter==2 && d.grid.width==1024 && d.grid.height==10 &&
        length(d.map)==10240 && length(d.map.filter(fn(v)=>v==0.5))==515,fn(e)=>false);
}
