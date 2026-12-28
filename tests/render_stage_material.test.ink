module Studio.RenderStageMaterialTests;

import "../src/render_stage_material.ink" as mat;
import "../src/render_stage_stack.ink" as look;
import "../src/render_color_stages.ink" as c;
import "../src/pixel_look.ink" as pixel;
import "../src/rig.ink" as r;

// ee23e527 render-stages.js and rendering/color-stages.js. Record the
// first seven rows of texImage2D for the 512x2 RGBA16F surface texture.
// Expected words are Float32Array values rounded to half and widened.
// The animated buffer contains zeroes, anim.base has the authored colors.
fn heights()->List<f32> {return [-1.0,0.0,0.01,1.0,1.0,0.0,1.0];}
fn rest()->List<f32> {
    var values:Buffer<f32>=buffer_fill(112,0.0);
    var i:u32=0;
    for y in heights() {
        values=values.set(i+1,y).set(i+7,7360560.0);
        i=i+16;
    }
    return values.freeze();
}
fn scene()->mat.World {
    let anim:Buffer<f32>=buffer_fill(112,0.0);
    let w=mat.world(7,anim.freeze());
    return mat.World{..w,rest:Some(rest()),albedo:[0x804001,0,0,0x804001,0,1,0x804001],owners:[1,0,0,1,1,1,0]};
}
fn stacks()->look.Book {
    return look.book([[pixel.step("saturation",0f64)],[pixel.step("exposure",-1f64)],
        [pixel.step("exposure",1f64)],[pixel.step("saturation",0f64)]]);
}
fn active(id:u32,weight:f64)->c.Active {
    return c.Active{id:id,weight:weight,stackAmount:1f64};
}
fn entry(kind:String,id:u32,order:f64,weight:f64,mask:Option<mat.Mask>)->mat.Rule {
    return mat.Rule{stage:kind,order:order,stack:active(id,weight),mask:mask};
}
fn rules()->Result<mat.Rules,String> {
    let mask=mat.axis(r.identity().y,r.zero(),-1f64,1f64,2,false)?;
    let paint=entry("material",0,5f64,0.75f64,Some(mask));
    let shade=entry("lit",1,0f64,0.8f64,Some(mask));
    let local=[entry("material",2,-5f64,0.25f64,None),entry("lit",3,1f64,0.6f64,None)];
    return Ok(mat.Rules{global:[paint,shade],surfaces:[local]});
}
fn options(name:String,skip:Bool)->c.Upload {
    return c.Upload{..c.defaults(),capacity:513,stage:name,skipMasks:skip};
}
fn prepare(b:look.Book,u:c.Upload)->Result<look.Source,String> {
    let sets=rules()?;
    let upload=mat.upload(scene(),b,sets,u)?;
    return look.prepare(b,upload,3,2);
}
fn source(name:String,skip:Bool)->Result<look.Source,String> {
    return prepare(stacks(),options(name,skip));
}
fn firstRows()->List<u32> {
    return [
        0x3d608000,0x3d4ee000,0,0x3f800000,
        0x3d23e000,0xbbe74000,0xbd5da000,0x40000000,
        0x3d258000,0xbbe9a000,0xbd5fe000,0x40000000,
        0xbd054000,0x3da4e000,0x3d81a000,0x40400000,
        0x3e16a000,0x3d790000,0xbcd0e000,0x40400000,
        0,0,0,0x40800000,
        0xbd8f2000,0x3cb60000,0x3d2c6000,0x40a00000];
}
fn original(p:c.Plan)->Bool {
    return p.used && p.height==2 && length(p.rows)==4096 && length(p.groups)==5 &&
        p.rows.take(28)==firstRows() && p.rows.drop(4092)==[0,0,0,0];
}
fn test_scene_and_surface_rules_preserve_the_baked_albedo_and_exact_masked_deltas()->Bool {
    return source("",false).fold(fn(s)=>original(s.stages.surfaces),fn(e)=>false);
}
fn test_lit_only_uses_the_same_mask_groups_without_repainting_material()->Bool {
    return source("lit",false).fold(fn(s)=>s.stages.surfaces.rows.take(28)==[
        0,0,0,0x3f800000,
        0,0,0,0x40000000,
        0,0,0,0x40000000,
        0,0,0,0x40400000,
        0,0,0,0x40400000,
        0,0,0,0x40800000,
        0,0,0,0x40a00000],fn(e)=>false);
}
fn test_material_only_keeps_unquantized_mask_values_and_no_lit_slots()->Bool {
    return source("material",false).fold(fn(s)=>length(s.stages.surfaces.groups)==0 &&
        s.stages.surfaces.rows.take(28)==[
        0x3d608000,0x3d4ee000,0,0,
        0x3d23e000,0xbbe74000,0xbd5da000,0,
        0x3d258000,0xbbe9a000,0xbd5fe000,0,
        0xbd054000,0x3da4e000,0x3d81a000,0,
        0x3e16a000,0x3d790000,0xbcd0e000,0,
        0,0,0,0,
        0xbd8f2000,0x3cb60000,0x3d2c6000,0],fn(e)=>false);
}
fn test_skipped_masks_do_not_share_the_wrong_albedo_cache_entry()->Bool {
    return source("",true).fold(fn(s)=>length(s.stages.surfaces.groups)==1 &&
        s.stages.surfaces.rows.take(28)==[
        0x3d608000,0x3d4ee000,0,0x3f800000,
        0,0,0,0,
        0,0,0,0,
        0x3d608000,0x3d4ee000,0,0x3f800000,
        0x3d40c000,0x3da0a000,0x3de0e000,0x3f800000,
        0,0,0,0x3f800000,
        0,0,0,0],fn(e)=>false);
}
// Probe original byte lookup texels 12, 122 and 1511 in all five layers.
fn values(s:look.Source,slot:u32)->List<u32> {
    let taps:List<u32>=[12,122,1511];
    return taps.map(fn(i)=>c.litWord(look.previewLit(s,slot,c.lattice(i))));
}
fn colors(s:look.Source)->Bool {
    return values(s,1)==[0xff17174a,0xff3f2e8b,0xff502e54] &&
        values(s,2)==[0xff000064,0xff2100b8,0xff54115c] &&
        values(s,3)==[0xff0e0e2c,0xff261c54,0xff301c33] &&
        values(s,4)==[0xff12123a,0xff31246e,0xff3f2442] &&
        values(s,5)==[0xff00004d,0xff19008c,0xff400d46];
}
fn test_lit_lookup_shares_rounded_masks_while_exact_material_deltas_differ()->Bool {
    return source("",false).fold(fn(s)=>colors(s),fn(e)=>false);
}
fn baked()->Result<Bool,String> {
    let s=source("",true)?;
    let display=look.bake(s)?;
    let v=c.unpack(0x705030);
    let row=c.bindSurface(display.post.stages,true,0);
    let color=c.material(v,row);
    return Ok(row.slot==1 && color!=v && look.lit(display,row.slot,color)==look.previewLit(s,1,color) &&
        look.lit(display,0,v)==v && look.lit(display,2,v)==v);
}
fn test_the_selected_surface_drives_the_baked_lit_page_with_the_repainted_color()->Bool {
    return baked().fold(fn(v)=>v,fn(e)=>false);
}
fn pool()->c.Pool {
    return c.Pool{..c.dry(),wet:true,linked:true,first:80,end:90,near:2f64,far:3f64,
        extinction:c.rgb(0.1f64,0.12f64,0.4f64),tint:c.rgb(0.2f64,0.4f64,0.9f64),
        deepTint:c.rgb(0.1f64,0.3f64,0.5f64),surface:c.rgb(0.55f64,0.25f64,0.1f64),reflection:[active(1,1f64)]};
}
fn optics(name:String)->Result<look.Source,String> {
    let b=look.Book{..stacks(),medium:[active(2,0.5f64)]};
    let u=c.Upload{..options(name,false),pool:pool(),optics:true};
    return prepare(b,u);
}
fn pond(s:look.Source)->Bool {
    let q=c.bindPoolOptics(s.stages,true);
    let v=q.pool;
    let reflection=c.litWord(look.previewLit(s,q.reflectionSlot,c.rgb(1f64,1f64,1f64)));
    return q.reflectionSlot==6 && reflection==0xff808080 && v.linked && v.first==80 && v.end==90 &&
        v.extinction==pool().extinction && v.tint==c.rgb(0.30000000000000004f64,0.6000000000000001f64,1f64) &&
        v.deepTint==c.rgb(0.15000000000000002f64,0.44999999999999996f64,0.75f64) &&
        v.surface==c.rgb(0.8250000000000001f64,0.375f64,0.15000000000000002f64);
}
fn test_water_is_clamped_after_medium_transfer_and_reflection_follows_all_five_layers()->Bool {
    return optics("").fold(fn(s)=>pond(s),fn(e)=>false);
}
fn dry(s:look.Source)->Bool {
    let q=c.bindPoolOptics(s.stages,true);
    let off=c.bindPoolOptics(s.stages,false);
    return q.reflectionSlot==0 && q.pool.tint==pool().tint && q.pool.surface==pool().surface &&
        off.pool.linked && !off.pool.wet && off.reflectionSlot==0;
}
fn test_isolated_or_disabled_stages_keep_ungraded_water()->Bool {
    return optics("lit").fold(fn(s)=>dry(s),fn(e)=>false) && optics("off").fold(fn(s)=>dry(s),fn(e)=>false);
}
fn test_five_distinct_groups_exceed_a_four_layer_device_limit()->Bool {
    let low=c.Upload{..options("",false),maximum:4};
    return prepare(stacks(),low).fold(fn(s)=>false,fn(e)=>e=="Too many WebGL lit look combinations");
}
fn test_a_truncated_rest_frame_and_invalid_axes_are_rejected()->Bool {
    let blank=mat.Rules{global:[mat.rule("material",0)],surfaces:[]};
    let broken=mat.world(1,[]);
    let bad=mat.axis(r.point(0f64,1e-9f64,0f64),r.zero(),0f64,1f64,0,false);
    return bad.fold(fn(v)=>false,fn(e)=>true) &&
        mat.upload(broken,stacks(),blank,c.defaults()).fold(fn(u)=>false,fn(e)=>true);
}
