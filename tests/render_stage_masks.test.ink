module Studio.RenderStageMasksTests;
import "../src/render_stage_masks.ink" as masks;
import "../src/render_stage_material.ink" as mat;
import "../src/render_stage_stack.ink" as look;
import "../src/render_color_stages.ink" as c;
import "../src/render_spatial_grade.ink" as spatial;
import "../src/splats_effects.ink" as fx;
import "../src/pixel_look.ink" as pixel;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;

// ee23e527: spatial-grade.bake(..., {rise:(x,y,z)=>.4*x+.6*z}),
// spatial-grade.context, splat-effects.prepareMask, then the original
// rendering/color-stages.upload(world,"",false,false). The animated
// rows are blank. Positions and packed colors are in anim.base.
fn points()->List<r.Point> {
    return [r.point(0.125f64,0.5f64,0.125f64),r.point(0.625f64,0.5f64,0.125f64),
        r.point(0.125f64,0.5f64,0.625f64),r.point(0.625f64,0.5f64,0.625f64),
        r.point(0.5f64,0.5f64,0.5f64),r.point(1.125f64,0.5f64,0.625f64),
        r.point(-0.125f64,0.5f64,0.125f64)];
}
fn world()->mat.World {
    var rest:Buffer<f32>=buffer_fill(112,0.0);
    var i:u32=0;
    for p in points() {
        rest=rest.set(i,f32_from_f64(p.x)).set(i+1,0.5).set(i+2,f32_from_f64(p.z)).set(i+7,7360560.0);
        i=i+16;
    }
    let animated:Buffer<f32>=buffer_fill(112,0.0);
    return mat.World{..mat.world(7,animated.freeze()),rest:Some(rest.freeze())};
}
fn probe(p:r.Point)->c.Source {
    let q=c.Point{x:p.x,y:p.y,z:p.z};
    let s=c.Sample{position:q,worldPosition:q,normal:[],time:0f64};
    return c.Source{packed:0,color:c.rgb(0f64,0f64,0f64),albedo:[],cacheKey:0,sample:[s]};
}
fn baked()->Result<spatial.Grade,String> {
    let b=spatial.Bounds{min:r.zero(),max:r.point(1f64,1f64,1f64),size:r.point(2f64,1f64,2f64)};
    return spatial.bake(b,["rise"],fn(name)=>fn(p)=>0.4f64*p.x+0.6f64*p.z);
}
fn queried(name:String,fallback:Option<f64>)->Result<masks.Source,String> {
    let a=baked()?;
    return masks.query(Some(a),name,fallback);
}
fn texture()->masks.Texture {
    let frame=masks.rgba(2,2,[255,0,0,255,0,255,0,128,0,0,255,0,127,127,127,192]);
    return masks.Texture{..frame,channel:3};
}
fn indexed()->masks.Indexed {return masks.cel(2,2,[-1,0,1,2],[255,128,255,64]);}
fn samples(s:Result<masks.Source,String>,mode:u32,invert:Bool)->List<f64> {
    let result:Result<mat.Mask,String>=s.fold(fn(k)=>mat.projected(k,true,0f64,1f64,mode,invert),fn(e)=>Err(e));
    return result.fold(fn(m)=>points().map(fn(p)=>mat.coverage(m,probe(p))),fn(e)=>[]);
}
fn close(a:List<f64>,b:List<f64>)->Bool {
    var i:u32=0;
    var ok:Bool=length(a)==length(b);
    for v in b {
        ok=ok && g.abs(v-a.at_or(i, -1f64))<0.0000001f64;
        i=i+1;
    }
    return ok;
}
fn test_grade_centers_interpolate_in_world_space_and_clear_outside_the_volume()->Bool {
    let v=samples(queried("rise",None),2,false);
    return close(v,[0.25098039215686274f64,0.40098039215686276f64,0.4745098039215686f64,
        0.6245098039215686f64,0.5f64,0f64,0f64]);
}
fn test_invert_only_applies_to_a_grade_value_or_explicit_fallback()->Bool {
    let missing=samples(queried("absent",None),2,true);
    let defined=samples(queried("absent",Some(0.25f64)),2,true);
    let outside=samples(queried("rise",None),2,true);
    return missing.take(2)==[0f64,0f64] && defined.take(2)==[0.75f64,0.75f64] && outside.drop(5)==[1f64,1f64];
}
fn test_alpha_weights_mask_luminance_before_the_material_curve()->Bool {
    return close(samples(masks.texture(texture()),2,false),[0.3f64,0.27607843137254906f64,0f64,
        0.37499423298731255f64,0.37499423298731255f64,0f64,0f64]);
}
fn test_crop_and_smooth_invert_keep_the_exclusive_upper_uv_boundary()->Bool {
    let q=masks.Texture{..texture(),scale:fx.UV{u:0.5f64,v:0.5f64},offset:fx.UV{u:0.125f64,v:0.125f64}};
    return close(samples(masks.texture(q),0,true),[0.784f64,1f64,1f64,1f64,0.6836018598366476f64,1f64,1f64]);
}
fn test_indexed_top_left_keeps_slot_zero_and_distinguishes_null_and_partial_alpha()->Bool {
    return close(samples(masks.indexed(indexed()),2,false),[1f64,0.25098039215686274f64,0f64,
        0.5019607843137255f64,0.5019607843137255f64,0f64,0f64]);
}
fn test_bottom_left_indexed_wrap_includes_the_negative_u_edge()->Bool {
    let q=masks.Indexed{..indexed(),top:false,wrap:true};
    return close(samples(masks.indexed(q),2,false),[0f64,0.5019607843137255f64,1f64,
        0.25098039215686274f64,0.25098039215686274f64,1f64,0.5019607843137255f64]);
}
fn rgb(projection:masks.Projection)->masks.Texture {
    let img=fx.Image{width:2f64,height:1f64,frames:2f64,channels:3f64,fps:4f64,wrap:true,repeat:true};
    return masks.Texture{..texture(),image:img,channel:1,projection:projection,
        frames:[[0,64,0,255,128,128],[255,165,1,0,221,0]]};
}
fn timed(s:masks.Source,t:f64)->f64 {
    return masks.sample(s,r.point(0.125f64,0f64,0.125f64),t).fold(fn(v)=>255f64*v,fn(unit)=> -1f64);
}
fn ticks(s:masks.Source)->Bool {
    return close([timed(s,-0.15f64),timed(s,0.2f64),timed(s,0.35f64),timed(s,0.51f64),timed(s,0.8f64)],
        [64f64,64f64,165f64,64f64,165f64]);
}
fn test_rgb_is_opaque_and_obeys_the_held_first_frame_and_repeat_clock()->Bool {
    return masks.texture(rgb(masks.xz())).fold(fn(s)=>ticks(s),fn(e)=>false);
}
fn strip()->Result<masks.Source,String> {
    let uv=masks.ribbon([r.zero(),r.identity().x,r.point(1f64,0f64,1f64)],r.identity().y)?;
    return masks.texture(masks.Texture{..rgb(uv),scale:fx.UV{u:2f64,v:1f64}});
}
fn sample(s:masks.Source,x:f64,z:f64)->f64 {
    return masks.sample(s,r.point(x,0.5f64,z),0f64).fold(fn(v)=>255f64*v,fn(unit)=> -1f64);
}
fn corners(s:masks.Source)->List<f64> {
    return [sample(s,-0.375f64,0.2f64),sample(s,0.125f64,0.25f64),
        sample(s,0.625f64,0.75f64),sample(s,1.125f64,0.875f64)];
}
fn test_ribbon_uses_distance_along_the_path_including_the_negative_end()->Bool {
    return strip().fold(fn(s)=>close(corners(s),[128f64,64f64,128f64,128f64]),fn(e)=>false);
}
fn sleeve()->Result<masks.Source,String> {
    let uv=masks.cylinder(r.zero(),r.identity().x,r.identity().y,0.15915494309189535f64)?;
    let image=fx.Image{..texture().image,wrap:true};
    return masks.texture(masks.Texture{..texture(),channel:4,projection:uv,image:image});
}
fn test_cylinder_samples_height_and_wrapped_angle_at_the_authored_radius()->Bool {
    return sleeve().fold(fn(s)=>close(corners(s),[192f64,192f64,192f64,192f64]) &&
        g.abs(timed(s,0f64)-128f64)<0.00001f64,fn(e)=>false);
}
fn invalid(s:Result<masks.Source,String>)->Bool {return s.fold(fn(k)=>false,fn(e)=>true);}
fn test_invalid_cels_bytes_and_mask_transforms_are_rejected_before_sampling()->Bool {
    let x=masks.rgba(1,1,[0,0,0,256]);
    let y=masks.Indexed{..indexed(),alpha:[0,255]};
    let z=masks.Texture{..texture(),scale:fx.UV{u:1f64,v:0f64}};
    return invalid(masks.texture(x)) && invalid(masks.indexed(y)) && invalid(masks.texture(z)) &&
        masks.plane(r.zero(),r.identity().x,r.identity().x).fold(fn(p)=>false,fn(e)=>true);
}

fn referenceWords()->List<u32> {
    return [
        0x3ceb6000,0x3c87c000,0x3b902000,0x3f800000,
        0x3d0f2000,0x3ce8c000,0x3cb32000,0x40000000,
        0x3cb5e000,0x3d178000,0x3d542000,0,
        0x3d564000,0x3d36c000,0x3d174000,0x40400000,
        0x3d3be000,0x3d0f6000,0x3cc5e000,0x40400000,
        0,0,0,0,
        0,0,0,0];
}
fn book()->look.Book {
    return look.book([[pixel.step("exposure",0.5f64)],[pixel.step("saturation",0f64)],
        [pixel.step("exposure",-0.5f64)],[pixel.step("saturation",1.5f64)]]);
}
fn entry(stage:String,id:u32,weight:f64,order:f64,m:mat.Mask)->mat.Rule {
    return mat.Rule{stage:stage,stack:c.Active{id:id,weight:weight,stackAmount:1f64},order:order,mask:Some(m)};
}
fn mask(s:Result<masks.Source,String>,worldSpace:Bool)->Result<mat.Mask,String> {
    let data=s?;
    return mat.projected(data,worldSpace,0f64,1f64,2,false);
}
fn sets()->Result<mat.Rules,String> {
    let a=mask(queried("rise",None),true)?;
    let b=mask(masks.texture(texture()),false)?;
    let d=mask(masks.indexed(indexed()),false)?;
    let rules=[entry("material",0,0.6f64,0f64,a),entry("material",1,0.5f64,1f64,b),
        entry("lit",2,0.8f64,0f64,d),entry("lit",3,0.3f64,1f64,b)];
    return Ok(mat.Rules{global:rules,surfaces:[]});
}
fn display(skip:Bool)->Result<look.Source,String> {
    let rules=sets()?;
    let u=mat.upload(world(),book(),rules,c.Upload{..c.defaults(),skipMasks:skip})?;
    return look.prepare(book(),u,7,1);
}
fn taps(s:look.Source,slot:u32)->List<u32> {
    let ids:List<u32>=[12,122,1511];
    return ids.map(fn(i)=>c.litWord(look.previewLit(s,slot,c.lattice(i))));
}
fn layers(s:look.Source)->Bool {
    return length(s.stages.surfaces.groups)==3 && taps(s,1)==[0xff000065,0xff1f00b9,0xff530f5c] &&
        taps(s,2)==[0xff00007b,0xff2700e1,0xff651270] && taps(s,3)==[0xff000074,0xff2300d5,0xff5f1069];
}
fn test_original_material_upload_combines_query_and_texture_without_rounding_coverage()->Bool {
    return display(false).fold(fn(s)=>s.stages.surfaces.rows.take(28)==referenceWords(),fn(e)=>false);
}
fn test_indexed_and_texture_lighting_masks_share_their_three_quantized_tables()->Bool {
    return display(false).fold(fn(s)=>layers(s),fn(e)=>false);
}
fn test_skipping_all_masks_retains_the_original_material_and_no_light_tables()->Bool {
    return display(true).fold(fn(s)=>!s.stages.surfaces.used && length(s.stages.surfaces.groups)==0,fn(e)=>false);
}
