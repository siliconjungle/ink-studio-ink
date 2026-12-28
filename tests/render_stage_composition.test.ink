module Studio.RenderStageCompositionTests;

import "std:json" as json;
import "render_composition_fixture.ink" as scene;
import "render_look_fixture.ink" as f;
import "../src/render_stage_stack.ink" as look;
import "../src/render_stage_optics.ink" as optics;
import "../src/render_stage_settings.ink" as settings;
import "../src/render_color_stages.ink" as c;

// Studio ee23e527e767bd90a47edc8a817c6774dbfd7a83
// Read create().upload(world,stage,skipMasks,opticsOn) texImage2D
// rows, the four original texImage3D RGBA8 texels in each 625 x 25
// layer below, and the bindPoolOptics uniforms. The 512-wide surface
// buffer stores the original float32 delta converted to RGBA16F.
fn slots(s:look.Source)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for i in 0..6 {out=out.push(c.bindSurface(s.stages,true,i).slot);}
    return out.freeze();
}
fn tap(b:look.Book,job:c.LookupTable,k:u32)->u32 {
    return look.page(b,job,k,1).words.at_or(0,0);
}
fn group(s:look.Source,slot:u32)->List<u32> {
    let rules=s.stages.surfaces.groups.at_or(slot-1,[]);
    let job=c.LookupTable{offset:(slot-1)*15625,continuous:false,rules:rules};
    return [tap(s.book,job,0),tap(s.book,job,12),tap(s.book,job,7812),tap(s.book,job,15624)];
}
fn dim()->List<u32> {return [0xff000000,0xff000040,0xff404040,0xff808080];}
fn same()->List<u32> {return [0xff000000,0xff000080,0xff808080,0xffffffff];}
fn mirror()->List<u32> {return [0xff440022,0xff440022,0xffffdaa6,0xffffffff];}
fn dark()->List<u32> {return [0xff604020,0xff604020,0xff604020,0xffa06080];}
fn light()->List<u32> {return [0xffc08040,0xffc08040,0xffc08040,0xffffc0ff];}
fn alias()->List<u32> {return [0xff21984a,0xff21984a,0xff21984a,0xff21984a];}
fn test_masked_solid_and_live_glass_slots_stay_distinct_and_do_not_escape_to_post()->Bool {
    return scene.render(scene.base()).fold(fn(s)=>slots(s)==[1,2,3,3,4,5] && !s.stages.post &&
        length(s.stages.palettes)==0 && length(s.stages.surfaces.groups)==6,fn(e)=>false);
}
fn threshold(s:look.Source)->Bool {
    // Center .5 times .95 stays below half for paint but its four-bit
    // lit coverage is 8/15. Center .54 shares this LUT and takes paint.
    let a=c.bindSurface(s.stages,true,2);
    let b=c.bindSurface(s.stages,true,3);
    return a.delta==c.black() && a.slot==b.slot && group(s,a.slot)==dark() &&
        b.delta==c.rgb(0.7646484375f64,0.01568603515625f64,-0.313720703125f64);
}
fn test_lighting_rounds_coverage_before_the_palette_gate_and_paint_does_not()->Bool {
    return scene.render(scene.base()).fold(fn(s)=>threshold(s),fn(e)=>false);
}
fn test_a_subhalf_lit_gate_still_allocates_a_distinct_original_lookup()->Bool {
    return scene.render(scene.base()).fold(fn(s)=>group(s,1)==dim() && group(s,2)==dim() &&
        c.bindSurface(s.stages,true,1).delta==c.black(),fn(e)=>false);
}
fn glass(s:look.Source)->Bool {
    let row=c.bindSurface(s.stages,true,4);
    let wanted=c.rgb(1.6552734375f64,0.282470703125f64,-0.2509765625f64);
    return row.delta==wanted && group(s,4)==light() && group(s,5)==alias() &&
        c.bindSurface(s.stages,true,5).delta==c.black();
}
fn test_glass_boost_follows_surface_paint_and_the_vault_has_its_own_palette_alias()->Bool {
    return scene.render(scene.base()).fold(fn(s)=>glass(s),fn(e)=>false);
}
fn water(s:look.Source)->Bool {
    let visible=c.bindPoolOptics(s.stages,true);
    let hidden=c.bindPoolOptics(s.stages,false);
    let original=scene.pool();
    let p=visible.pool;
    return p.linked && p.wet && p.first==8 && p.end==17 && p.extinction==original.extinction &&
        p.tint==c.rgb(0.2f64,0.5f64,1f64) && p.deepTint==c.rgb(0.08f64,0.18f64,0.4f64) &&
        p.surface==c.rgb(0.4f64,0.7f64,1f64) && p.near==2f64 && p.far==5f64 &&
        visible.reflectionSlot==6 && hidden.reflectionSlot==0 && hidden.pool.linked && !hidden.pool.wet;
}
fn test_bound_water_color_and_depth_ranges_remain_separate_from_reflection()->Bool {
    return scene.render(scene.base()).fold(fn(s)=>water(s),fn(e)=>false);
}
fn test_the_last_reflection_layer_runs_ordered_stack_then_palette_then_stack()->Bool {
    return scene.render(scene.base()).fold(fn(s)=>group(s,6)==mirror() &&
        c.litWord(look.previewLit(s,6,c.rgb(0.5f64,0.5f64,0.5f64)))==0xffffdaa6,fn(e)=>false);
}
fn test_skip_masks_retains_the_unmasked_glass_alias_and_optical_lookups()->Bool {
    let u=c.Upload{..scene.base(),skipMasks:true};
    return scene.render(u).fold(fn(s)=>slots(s)==[1,1,1,1,2,3] && group(s,2)==same() && group(s,3)==alias() &&
        group(s,4)==mirror() && s.stages.surfaces.reflectionSlot==4,fn(e)=>false);
}
fn test_lit_preview_has_no_water_transform_or_reflection_and_never_paints()->Bool {
    let u=c.Upload{..scene.base(),stage:"lit"};
    return scene.render(u).fold(fn(s)=>slots(s)==[1,2,3,3,4,5] && s.stages.surfaces.reflectionSlot==0 &&
        c.bindSurface(s.stages,true,4).delta==c.black() && group(s,4)==light() && s.stages.pool==scene.pool(),fn(e)=>false);
}
fn test_a_full_lit_bank_rejects_the_extra_reflection_without_losing_a_surface()->Bool {
    let u=c.Upload{..scene.base(),maximum:5};
    return scene.render(u).fold(fn(s)=>false,fn(e)=>e=="Too many WebGL lit look combinations") &&
        scene.render(c.Upload{..u,optics:false}).fold(fn(s)=>slots(s)==[1,2,3,3,4,5] &&
            length(s.stages.surfaces.groups)==5 && s.stages.pool==scene.pool(),fn(e)=>false);
}
fn isolated(weight:String,target:String)->Result<look.Source,String> {
    let pair=f.pair("palette",json.array([json.text("#78342a")]));
    let row=json.object([scene.medium(target),f.pair("weight",f.number(weight)),pair]);
    let o=optics.prepare(json.array([row]),scene.assets())?;
    return scene.quiet(o,scene.base());
}
fn test_a_reflection_only_world_keeps_the_layer_below_and_at_half_strength()->Bool {
    let below=isolated("0.49","mirror");
    let half=isolated("0.5","mirror");
    let red:List<u32>=[0xff2a3478,0xff2a3478,0xff2a3478,0xff2a3478];
    return below.fold(fn(s)=> !s.stages.active && !s.stages.surfaces.used && group(s,1)==same(),fn(e)=>false) &&
        half.fold(fn(s)=>s.stages.surfaces.reflectionSlot==1 && group(s,1)==red,fn(e)=>false);
}
fn test_an_unrelated_medium_does_not_claim_a_lookup_slot()->Bool {
    return isolated("1","Cloud").fold(fn(s)=>s.stages.surfaces.reflectionSlot==0 &&
        length(s.stages.surfaces.groups)==0,fn(e)=>false);
}
fn reserved(p:c.Palette)->Bool {
    let exact=c.quantizeStage(p,c.rgb(1.1f64,-0.2f64,0f64),0,0,false);
    let tie=c.quantizeStage(p,c.rgb(0.5f64/255f64,0f64,0f64),0,0,false);
    let below=c.quantizeStage(p,c.rgb(0.49f64/255f64,0f64,0f64),0,0,false);
    return exact==c.rgb(1f64,0f64,0f64) && c.litWord(tie)==0xff101010 && below==c.black();
}
fn test_the_stage_binder_protects_rounded_packed_rgb_including_out_of_gamut_colors()->Bool {
    let locked=json.array([json.text("#ff0000"),json.text("#000000")]);
    let palette=f.pair("palette",json.array([json.text("#101010")]));
    return settings.palette(json.object([palette,f.pair("reserved",locked)])).fold(fn(p)=>reserved(p),fn(e)=>false);
}
