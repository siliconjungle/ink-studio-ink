module Studio.RenderStageSceneTests;

import "std:json" as json;
import "render_scene_fixture.ink" as tones;
import "render_table_fixture.ink" as tables;
import "render_baked_fixture.ink" as baked;
import "render_look_fixture.ink" as f;
import "../src/render_stage_scene.ink" as scene;
import "../src/render_stage_settings.ink" as settings;
import "../src/render_stage_ranks.ink" as noise;
import "../src/render_stage_driver.ink" as driver;
import "../src/render_stage_stack.ink" as look;
import "../src/render_stage_material.ink" as mat;
import "../src/render_stage_pixels.ink" as frames;
import "../src/render_shadow_art.ink" as art;
import "../src/render_color_stages.ink" as c;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;
import "../src/render_grid.ink" as image;

// Original color-stages.js create(...,{stages,blueNoise}).upload with
// world.look.renderStages=look.stages and a zero-splat world. Sample the
// recorded RGBA8 625 x 25 texels in display RGB, then call the original
// palette.index(rgb,x,y,true) in top-down pixel order. The trace values
// are plan.at(-1).frame[0].stack.sample([.2,.45,.6]) before quantization.
fn screen(raw:json.Json,assets:settings.Resources)->Result<look.Source,String> {
    let plan=scene.prepare(raw,assets,None)?;
    return driver.display(plan,mat.world(0,[]),art.unnamed(),c.defaults(),3,2);
}
fn base(raw:json.Json)->Result<look.Source,String> {return screen(raw,settings.resources());}
fn camera()->c.Camera {
    return c.Camera{eye:r.zero(),view:r.identity(),near:0f64,far:1f64,x:1f64,y:1f64,ortho:false};
}
fn capture()->List<u32> {return [0,0x4080c0,0x998877,0xff0000,0x00ff00,0x0000ff];}
fn pixels(s:look.Source)->List<u32> {
    var result:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for word in capture() {
        let p=c.Pixel{x:rem_or(i,3,0),y:1-quot_or(i,3,0),depth:1f64,color:c.unpack(word)};
        result=result.push(c.litWord(look.preview(s,p,camera())));
        i=i+1;
    }
    return result.freeze();
}
fn traced(s:look.Source,expected:c.RGB)->Bool {
    let q=look.trace(s,r.zero(),c.rgb(0.2f64,0.45f64,0.6f64));
    let v=q.rgb;
    return length(q.contributions)==1 && g.abs(v.r-expected.r)<1e-12f64 &&
        g.abs(v.g-expected.g)<1e-12f64 && g.abs(v.b-expected.b)<1e-12f64;
}
fn test_empty_authored_frame_preserves_all_six_raw_pixels()->Bool {
    return base(json.array([])).fold(fn(s)=> !s.stages.active && !s.stages.post &&
        pixels(s)==[0xff000000,0xff4080c0,0xff998877,0xffff0000,0xff00ff00,0xff0000ff],fn(e)=>false);
}
fn test_overcast_authored_stops_reach_the_actual_display_lattice()->Bool {
    return base(tones.overcast()).fold(fn(s)=>traced(s,c.rgb(0.219835f64,0.46049230769230765f64,0.595875f64)) &&
        pixels(s)==[0xff000000,0xff5886b6,0xff9d8c75,0xffdf0706,0xff1ded16,0xff100ee2],fn(e)=>false);
}
fn test_amber_uses_all_eighteen_channel_stops_with_independent_endpoints()->Bool {
    return base(tones.amber()).fold(fn(s)=>traced(s,c.rgb(0.25442136363636364f64,0.462448f64,0.5299636f64)) &&
        pixels(s)==[0xff000000,0xff4487c7,0xff8b8d88,0xffdc0505,0xff14f312,0xff0b0aef],fn(e)=>false);
}
fn test_ink_wash_applies_the_weighted_ramp_even_to_black()->Bool {
    return base(tones.wash()).fold(fn(s)=> !s.stages.blackStable &&
        traced(s,c.rgb(0.306921568627451f64,0.4391029411764706f64,0.49168137254901956f64)) &&
        pixels(s)==[0xff090503,0xff5f84a3,0xff848680,0xff931b15,0xff44bc51,0xff353297],fn(e)=>false);
}
fn painted()->Result<look.Source,String> {
    let tile=noise.restore(5412f64,tones.ranks())?;
    return screen(tones.palette(),settings.Resources{..settings.resources(),tiles:[tile]});
}
fn colors()->List<u32> {return [0xff110906,0xff4884b3,0xff9e9180,0xff433425,0xff598e8d,0xff504471];}
fn tileOk(p:c.Palette)->Bool {
    if p.count!=48 || p.width!=32 || p.height!=32 || length(p.ranks)!=1024 {return false;}
    let data=c.paletteWords(p);
    var same:Bool=true;
    var i:u32=48;
    for rank in tones.ranks() {
        let sample=2f64*f64_from_u32(rank)+1f64;
        same=same && data.at_or(i,0)==f32_bits(f32_from_f64(sample/2048f64));
        i=i+1;
    }
    return same && length(data)==1072;
}
fn test_painted_palette_keeps_the_original_p73_upload_and_dithered_output()->Bool {
    return painted().fold(fn(s)=>length(s.stages.palettes)==1 &&
        foldl(s.stages.palettes,true,fn(p)=>fn(ok)=>ok && tileOk(p)) &&
        traced(s,c.rgb(0.2182155f64,0.4487655f64,0.5870955f64)) && pixels(s)==colors(),fn(e)=>false);
}
fn presented()->Result<Bool,String> {
    let source=painted()?;
    let display=look.bake(source)?;
    let imageData=image.Frame{w:3,h:2,pixels:capture(),alpha:true};
    let data=frames.Scene{color:imageData,camera:camera(),depth:[]};
    let shown=frames.present(display.post,data,3,2)?;
    return Ok(shown.pixels==colors());
}
fn test_scene_look_drives_baked_table_and_full_screen_presentation()->Bool {
    return presented().fold(fn(ok)=>ok,fn(e)=>false);
}
fn rejected(ranks:List<u32>)->Bool {return noise.restore(5412f64,ranks).fold(fn(tile)=>false,fn(e)=>true);}
fn test_a_repeated_or_missing_rank_never_enters_the_retained_scene()->Bool {
    let values=tones.ranks();
    let prefix=values.take(1023);
    return rejected(prefix) && rejected(prefix.concat([493])) && rejected(prefix.concat([1024]));
}
fn dither(seed:String)->Result<c.Palette,String> {
    let options=json.object([f.pair("seed",json.number(seed)),f.pair("pattern",json.text("blue-noise"))]);
    let palette=json.array([json.text("#ffffff")]);
    return settings.palette(json.object([f.pair("dither",options),f.pair("palette",palette)]));
}
fn test_zero_strength_skips_the_rank_generator_but_validates_the_signed_seed()->Bool {
    return dither("-7").fold(fn(p)=>p.width==4 && p.height==4 && p.amount==0f64,fn(e)=>false) &&
        dither("0.5").fold(fn(p)=>false,fn(e)=>true) && dither("9007199254740992").fold(fn(p)=>false,fn(e)=>true);
}
fn bad(entry:json.Json)->Bool {return base(json.array([entry])).fold(fn(s)=>false,fn(e)=>true);}
fn test_unresolved_stages_and_illegal_selectors_fail_before_upload()->Bool {
    let frame=f.pair("stage",json.text("frame"));
    let p=f.pair("stack",json.object([f.pair("name",json.text("Travel")),f.pair("steps",json.array([]))]));
    return bad(json.object([frame])) && bad(json.object([frame,p,f.pair("palette",json.object([]))])) &&
        bad(json.object([frame,p,f.pair("order",json.number("1.25"))])) &&
        bad(json.object([frame,p,f.pair("select",f.obj("foliage",json.text("green")))]));
}

// The same original frame upload as above, with the 2x2x2 table in
// render_table_fixture. An authored table transfer runs before the
// renderer computes its own quantized 25x25x25 presentation texture.
fn lutStep(lut:json.Json,extra:List<json.Member>)->json.Json {
    return json.object([tables.key("type","lut"),f.pair("lut",lut)].concat(extra));
}
fn matched(steps:List<json.Json>,want:c.RGB,words:List<u32>)->Bool {
    let stage=tones.stack("Cloud table",steps);
    let source=base(json.array([stage]));
    return source.fold(fn(s)=>traced(s,want) && pixels(s)==words,fn(e)=>false);
}
fn exposure()->json.Json {
    return json.object([tables.key("type","exposure"),f.pair("stops",f.number("0.75")),
        f.pair("color",tables.wide()),f.pair("amount",f.number("0.6"))]);
}
fn saturation()->json.Json {
    return json.object([tables.key("type","saturation"),f.pair("factor",f.number("0.65")),f.pair("color",tables.linear())]);
}
fn test_a_tetrahedral_lut_is_applied_before_uploading_the_frame_lattice()->Bool {
    let want=c.rgb(0.2515f64,0.546f64,0.5405f64);
    return matched([lutStep(tables.document([]),[])],want,
        [0xff0a2000,0xff4b76a4,0xff8c8e7a,0xfff58003,0xff33ff33,0xff1a40cc]);
}
fn test_a_trilinear_lut_changes_the_inner_texels_but_keeps_the_same_corners()->Bool {
    let want=c.rgb(0.25090000000000007f64,0.6003600000000001f64,0.56764f64);
    return matched([lutStep(tables.document([tables.key("interpolation","trilinear")]),[])],want,
        [0xff0a2000,0xff4c7da4,0xff8e9a78,0xfff58003,0xff33ff33,0xff1a40cc]);
}
fn test_the_table_can_transform_linear_light_before_the_final_display_transfer()->Bool {
    let want=c.rgb(0.2763981797657945f64,0.60384588235182f64,0.5927191837211825f64);
    return matched([lutStep(tables.document([f.pair("color",tables.linear())]),[])],want,
        [0xff386300,0xff6190ae,0xff979f7b,0xfffabc19,0xff7cff7c,0xff5989e7]);
}
fn test_display_p3_and_custom_domains_apply_to_the_entire_frame()->Bool {
    let want=c.rgb(0.03069759525736263f64,0.3493260110579097f64,0.3335347121028951f64);
    return matched([lutStep(tables.wideTable(),[])],want,
        [0xff1c3109,0xff2c506b,0xff565f38,0xffd67b00,0xff21dc00,0xff2042ae]);
}
fn test_a_step_contract_supersedes_the_table_contract_but_retains_its_domain()->Bool {
    let want=c.rgb(0.5508987373693779f64,0.4814072622316617f64,0.5222629363412994f64);
    return matched([lutStep(tables.wideTable(),[f.pair("color",tables.linear())])],want,
        [0xff426e7c,0xff558bce,0xff8987a8,0xfff3ac85,0xff5cb586,0xff5989e7]);
}
fn test_arithmetic_steps_use_normalized_local_color_then_blend_in_working_srgb()->Bool {
    let want=c.rgb(0.21284743100144915f64,0.3485140425809758f64,0.4949127042923905f64);
    return matched([exposure(),saturation()],want,
        [0xff000000,0xff5877bb,0xff867567,0xffff5b5b,0xff9dff8c,0xff7572ff]);
}
fn test_lookup_headers_color_contracts_and_scene_remap_rejection_are_preserved()->Bool {
    let indexed=json.object([tables.key("type","paletteRemap"),f.pair("remap",json.object([]))]);
    let invalid=lutStep(tables.document([tables.key("domainPolicy","repeat")]),[]);
    let contract=lutStep(tables.document([]),[f.pair("color",f.obj("output",json.text("rgb")))]);
    let swatches=json.object([tables.key("type","swatchReplace"),f.pair("replacements",json.object([])),
        f.pair("color",tables.linear())]);
    return bad(tones.stack("Indexed",[indexed])) && bad(tones.stack("Invalid",[invalid])) &&
        bad(tones.stack("Contract",[contract])) && bad(tones.stack("Swatches",[swatches]));
}
fn test_display_pixels_for_ramp_stops_mix_extended_triples_with_display_rgb_in_the_declared_output()->Bool {
    let want=c.rgb(-0.03430311632146088f64,0.4451967119283587f64,0.6044951194992525f64);
    return matched([tables.curve(tables.ramp(),[])],want,
        [0xff663b26,0xffcaa300,0xffc09900,0xff754a21,0xff455b9a,0xffa98100]);
}
fn test_display_pixels_for_a_missing_channel_passes_through_both_primaries_before_leaving_the_contract()->Bool {
    let want=c.rgb(-0.18058183600670372f64,0.4525513886869363f64,0.6008299376372835f64);
    return matched([tables.curve(tables.redOnly(),[])],want,
        [0xff00000d,0xff448463,0xff9a8a00,0xffff000d,0xff0aff00,0xff1522c0]);
}
fn test_display_pixels_for_scalar_handles_and_values_can_extend_beyond_the_working_space()->Bool {
    let want=c.rgb(0.2f64,0.45f64,0.7741793785177595f64);
    return matched([tables.curve(tables.bezier(),[])],want,
        [0xff050000,0xff5480c0,0xffc58877,0xffff0000,0xff05ff00,0xff0500ff]);
}
fn test_display_pixels_for_a_step_can_replace_the_input_and_output_contract_of_its_curve()->Bool {
    let want=c.rgb(0.5052679748302644f64,0.45f64,0.6f64);
    return matched([tables.curve(tables.redOnly(),[f.pair("color",tables.linear())])],want,
        [0xff000078,0xff4080d9,0xff9988a2,0xffff0078,0xff00ff78,0xff0000f3]);
}
fn test_baked_upload_recovers_the_nested_editable_transform_outside_either_table()->Bool {
    let entry=json.object([tables.key("stage","frame"),f.pair("stack",baked.nested())]);
    let source=base(json.array([entry]));
    let want=c.rgb(0.18794888888888892f64,0.5158224444444444f64,0.599952f64);
    return source.fold(fn(s)=>traced(s,want) &&
        pixels(s)==[0xff000000,0xff2871c4,0xffa09976,0xffff0000,0xff00ff00,0xff0000ff],fn(e)=>false);
}
