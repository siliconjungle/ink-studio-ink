module Studio.RenderEffectContextTests;

import "../src/render_effect_context.ink" as ctx;
import "../src/render_effect_field.ink" as field;
import "../src/render_stage_material.ink" as mat;
import "../src/render_stage_masks.ink" as masks;
import "../src/render_stage_stack.ink" as look;
import "../src/render_color_stages.ink" as c;
import "../src/splats_deposition.ink" as dep;
import "../src/splats_stamps.ink" as stamp;
import "../src/pixel_look.ink" as pixel;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;
import "render_effect_fixture.ink" as scene;

// ee23e527 kit/pam-splat-effects.context with an optional surface
// stamp bank, prepared two-dimensional deposition chart, and world
// deposition volume. The campaign's spatial grade does not require
// any of these three. Record prepareMask at t=0 and 1, then run the
// original colorStages upload with the same seven authored centers.
fn points()->List<r.Point> {
    return [r.point(-0.75f64,-0.5f64,-1f64),r.point(-0.75f64,0.5f64,-1f64),
        r.point(-0.25f64,0f64,0f64),r.point(0.25f64,0.5f64,1f64),
        r.point(-0.5f64,-0.5f64,-0.5f64),r.zero(),r.point(1.5f64,0f64,0f64)];
}
fn bank(depth:Bool,budget:u32)->Result<ctx.Entry,String> {
    let a=dep.grid(r.point(-1f64,-1f64,-1f64),r.point(1f64,1f64,1f64),r.point(2f64,2f64,if depth {2f64} else {1f64}),depth);
    let mist=dep.Channel{index:0,amount:0.8f64,decay:0f64,diffusion:if depth {0.125f64} else {0f64}};
    let fire=dep.Channel{index:1,amount:0.6f64,decay:0f64,diffusion:0f64};
    let e=dep.Event{at:r.point(-0.5f64,-0.5f64,-0.5f64),time:0f64,duration:1f64,
        lifetime:f64_from_bits(9218868437227405312),sigma:0.5f64,writes:if depth {[mist,fire]} else {[mist]}};
    if depth {return ctx.deposits("cloud",a,["mist","fire"],[e],1,budget);}
    return ctx.deposits("film",a,["ink"],[e],1,budget);
}
fn context(f:field.Field)->Result<ctx.Context,String> {
    let a=bank(true,32000000)?;
    let b=bank(false,32000000)?;
    return ctx.context([ctx.paint("ash",f),a,b],None);
}
fn sample(name:String,ch:String,t:f64)->Result<masks.Binding,String> {
    let f=scene.populated()?;
    let c0=context(f)?;
    return masks.field(c0,name,ch,t,masks.xz());
}
fn probe(q:masks.Source,p:r.Point)->f64 {
    return masks.sample(q,p,0f64).fold(fn(v)=>r.sat(v),fn(e)=> -1f64);
}
fn close(a:f64,b:f64)->Bool {return g.abs(a-b)<0.0000001f64;}
fn original(s:masks.Source,values:List<f64>)->Bool {
    var i:u32=0;
    var ok:Bool=true;
    for p in points() {
        ok=ok && close(probe(s,p),values.at_or(i, -2f64));
        i=i+1;
    }
    return ok;
}
fn test_named_effect_grid_uses_the_projected_xz_coordinates_and_closed_cells()->Bool {
    return sample("ash","warm",0f64).fold(fn(s)=>s.revision==2 &&
        original(s.source,[0.75f64,0.75f64,0f64,0.049247998744249344f64,0f64,0.049247998744249344f64,0f64]),fn(e)=>false);
}
fn test_two_dimensional_deposits_use_uv_and_ignore_elevation()->Bool {
    return sample("film","ink",0f64).fold(fn(s)=>original(s.source,
        [0.800000011920929f64,0.800000011920929f64,0.3559656802099198f64,0.03805643925443292f64,
        0.800000011920929f64,0.25779724260792136f64,0f64]),fn(e)=>false);
}
fn test_world_deposits_keep_both_heights_and_reject_outside_points()->Bool {
    return sample("cloud","mist",0f64).fold(fn(s)=>original(s.source,
        [0.800000011920929f64,0.10826822370290756f64,0.20207019743975252f64,0.0051503791473805904f64,
        0.800000011920929f64,0.14634315227158368f64,0f64]),fn(e)=>false);
}
fn diffuse()->Result<Bool,String> {
    let a=sample("cloud","mist",0f64)?;
    let b=masks.field(a.next,"cloud","mist",1f64,masks.xz())?;
    let c1=masks.field(b.next,"cloud","fire",1f64,masks.xz())?;
    let mist=original(b.source,[0.2828427255153656f64,0.10405202209949493f64,0.11139795201597735f64,
        0.020131081575527787f64,0.2828427255153656f64,0.09048956201877445f64,0f64]);
    return Ok(!a.reused && !b.reused && c1.reused && mist && close(probe(c1.source,r.point(-0.5f64,-0.5f64,-0.5f64)),0.6f64));
}
fn test_time_changes_rebuild_the_deposits_once_across_multiple_channels()->Bool {
    return diffuse().fold(fn(ok)=>ok,fn(e)=>false);
}

fn replace(c0:ctx.Context)->Result<ctx.Context,String> {
    let f=scene.populated()?;
    let b=field.brush([field.value("warm",0.7f64)]);
    let next=field.stamp(f,field.event(0.25f64,0f64,0f64,b))?;
    return ctx.replace(c0,ctx.paint("ash",next));
}
fn updated(q:masks.Binding,cloud:masks.Binding)->Result<Bool,String> {
    let p=r.point(0.25f64,0f64,0f64);
    let fresh=replace(cloud.next)?;
    let a=masks.field(fresh,"ash","warm",0f64,masks.xz())?;
    let b=masks.field(a.next,"cloud","mist",0f64,masks.xz())?;
    return Ok(!a.reused && b.reused && a.revision==3 && q.revision==2 &&
        close(probe(q.source,p),0.049247998744249344f64) && close(probe(a.source,p),0.7492480278015137f64));
}
fn revised()->Result<Bool,String> {
    let a=sample("ash","warm",0f64)?;
    let b=masks.field(a.next,"cloud","mist",0f64,masks.xz())?;
    return updated(a,b);
}
fn test_a_changed_stamp_at_the_same_time_keeps_the_other_cached_field_and_old_samples()->Bool {
    return revised().fold(fn(ok)=>ok,fn(e)=>false);
}
fn clocks()->Result<Bool,String> {
    let a=sample("ash","warm",1f64)?;
    let b=masks.field(a.next,"ash","frost",1f64,masks.xz())?;
    let c0=masks.field(b.next,"ash","warm",0f64,masks.xz())?;
    return Ok(!a.reused && b.reused && !c0.reused && original(a.source,
        [0.5199537873268127f64,0.5199537873268127f64,0f64,0.7751704454421997f64,0f64,0f64,0f64]));
}
fn test_the_time_cache_is_shared_across_grid_channels_but_invalidated_on_rewind()->Bool {
    return clocks().fold(fn(ok)=>ok,fn(e)=>false);
}
fn readers(f:field.Frame)->Bool {
    let l=f.layer;
    let warm:List<f64>=field.data(f,"warm").fold(fn(d)=>d,fn(e)=>[]);
    let mark:List<f64>=field.data(f,"mark").fold(fn(d)=>d,fn(e)=>[]);
    let a=stamp.sample(l.grid,l.open,warm,0.01f64,0.03f64);
    let b=stamp.sample(l.grid,l.open,mark,0.01f64,0.03f64);
    return nearReaders(f,a,b) && stamp.sampleChannel(l.grid,l.open,f.cells,3,0.01f64,0.03f64)==0f64;
}
fn nearReaders(f:field.Frame,a:f64,b:f64)->Bool {
    let l=f.layer;
    return close(a,0.04135657097408161f64) && close(b,0.3325598914912361f64) &&
        a==stamp.sampleChannel(l.grid,l.open,f.cells,0,0.01f64,0.03f64) &&
        b==stamp.sampleChannel(l.grid,l.open,f.cells,2,0.01f64,0.03f64);
}
fn test_the_original_single_plane_sample_agrees_with_in_place_channel_reads()->Bool {
    return scene.populated().fold(fn(s)=>field.frame(s,1f64).fold(fn(v)=>readers(v.image),fn(e)=>false),fn(e)=>false);
}
fn invalid(c0:ctx.Context,name:String,ch:String)->Bool {
    return ctx.bind(c0,name,ch,0f64).fold(fn(b)=>false,fn(e)=>true);
}
fn budgets()->Result<Bool,String> {
    let a=bank(true,15)?;
    let c0=ctx.context([a],None)?;
    let both=ctx.context([a,a],None);
    return Ok(invalid(c0,"cloud","mist") && invalid(c0,"cloud","none") && invalid(c0,"none","mist") &&
        both.fold(fn(v)=>false,fn(e)=>true));
}
fn test_duplicate_names_unknown_channels_and_exhausted_capture_work_are_rejected()->Bool {
    return budgets().fold(fn(ok)=>ok,fn(e)=>false);
}
fn test_an_unbound_context_has_no_implicit_effect_layers()->Bool {
    return ctx.context([],None).fold(fn(s)=>length(s.entries)==0 && invalid(s,"ash","warm"),fn(e)=>false);
}

fn world()->mat.World {
    var data:Buffer<f32>=buffer_fill(112,0.0);
    var i:u32=0;
    for p in points() {
        data=data.set(i,f32_from_f64(p.x)).set(i+1,f32_from_f64(p.y)).set(i+2,f32_from_f64(p.z)).set(i+7,7360560.0);
        i=i+16;
    }
    return mat.world(7,data.freeze());
}
fn rules(a:masks.Source,b:masks.Source)->Result<mat.Rules,String> {
    let paint=mat.projected(a,false,0f64,1f64,2,false)?;
    let shade=mat.projected(b,false,0f64,1f64,2,false)?;
    let p=mat.Rule{..mat.rule("material",0),stack:c.Active{id:0,weight:0.6f64,stackAmount:1f64},mask:Some(paint)};
    let q=mat.Rule{..mat.rule("lit",1),stack:c.Active{id:1,weight:0.9f64,stackAmount:1f64},mask:Some(shade)};
    return Ok(mat.Rules{global:[p,q],surfaces:[]});
}
fn upload(a:masks.Source,b:masks.Source)->Result<look.Source,String> {
    let book=look.book([[pixel.step("exposure",0.5f64)],[pixel.step("saturation",0f64)]]);
    let sets=rules(a,b)?;
    let state=mat.upload(world(),book,sets,c.defaults())?;
    return look.prepare(book,state,7,1);
}
fn display()->Result<look.Source,String> {
    let a=sample("ash","warm",0f64)?;
    let b=masks.field(a.next,"cloud","mist",0f64,masks.xz())?;
    return upload(a.source,b.source);
}
// The renderer uploads RGBA16F deltas plus a one-based lit layer.
// Compare each recorded component rounded to half and widened to f32.
fn words()->List<u32> {
    return [
        0x3d0fc000,0x3d6f8000,0x3da7a000,0x3f800000,
        0x3d0fc000,0x3d6f8000,0x3da7a000,0x40000000,
        0,0,0,0x40400000,
        0x3b170000,0x3b7ba000,0x3bb02000,0,
        0,0,0,0x3f800000,
        0x3b170000,0x3b7ba000,0x3bb02000,0x40000000,
        0,0,0,0];
}
fn test_named_surface_and_volume_masks_drive_the_original_seven_surface_rows()->Bool {
    return display().fold(fn(s)=>s.stages.surfaces.rows.take(28)==words(),fn(e)=>false);
}
fn taps(s:look.Source,slot:u32)->List<u32> {
    let ids:List<u32>=[12,122,1511];
    return ids.map(fn(i)=>c.litWord(look.previewLit(s,slot,c.lattice(i))));
}
fn tables(s:look.Source)->Bool {
    return length(s.stages.surfaces.groups)==3 && taps(s,1)==[0xff1c1c3f,0xff433779,0xff4b334e] &&
        taps(s,2)==[0xff050575,0xff2f09d7,0xff651a6e] && taps(s,3)==[0xff07076f,0xff310ecd,0xff621d6b];
}
fn test_the_original_lit_layer_texels_preserve_the_height_dependent_shade()->Bool {
    return display().fold(fn(s)=>tables(s),fn(e)=>false);
}
