module Studio.RenderStageSettingsTests;

import "std:json" as json;
import "render_look_fixture.ink" as f;
import "../src/render_color_stages.ink" as c;
import "../src/render_stage_settings.ink" as settings;
import "../src/render_driven_mask.ink" as region;
import "../src/render_stage_masks.ink" as masks;
import "../src/render_stage_material.ink" as mat;
import "../src/pixel_look.ink" as pixel;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;

// ee23e527 render-stages.prepare and apply for the named display stack,
// and pixel-look.preparePalette through the palette stage.
fn close(a:c.RGB,b:c.RGB)->Bool {
    return g.abs(a.r-b.r)<1e-8f64 && g.abs(a.g-b.g)<1e-8f64 && g.abs(a.b-b.b)<1e-8f64;
}
fn op(kind:String,rows:List<json.Member>)->json.Json {
    return json.object([f.pair("type",json.text(kind))].concat(rows));
}
fn number(key:String,raw:String)->json.Member {return f.pair(key,json.number(raw));}
fn vector(x:String,y:String,z:String)->json.Json {
    return json.array([json.number(x),json.number(y),json.number(z)]);
}
fn grade()->List<json.Json> {
    let contrast=op("contrast",[number("pivot","0.3"),number("factor","1.4")]);
    let hue=op("hue",[number("degrees","98"),number("amount","0.35")]);
    let sat=op("saturation",[number("factor","0.25")]);
    let correction=json.array([vector("0.01","-0.1","0.05"),vector("0.025","0.1","-0.08")]);
    let lab=op("oklabChroma",[f.pair("correction",correction),number("maxShift","0.125")]);
    let disabled=op("hue",[number("degrees","-73"),f.pair("enabled",json.boolean(false))]);
    return [contrast,hue,sat,lab,disabled];
}
fn stack(steps:List<json.Json>)->Result<settings.Stack,String> {
    return settings.stack(json.object([f.pair("name",json.text("Before rain")),f.pair("steps",json.array(steps))]));
}
fn sample(steps:List<json.Json>,color:c.RGB)->c.RGB {
    return stack(steps).fold(fn(s)=>pixel.stackSample(s.steps,color,0,s.amount),fn(e)=>c.black());
}
fn test_contrast_partial_hue_rotation_and_saturation_match_each_intermediate_color()->Bool {
    let s=c.rgb(0.2f64,0.45f64,0.6f64);
    return close(sample(grade().take(1),s),c.rgb(0.16f64,0.51f64,0.72f64)) &&
        close(sample(grade().take(2),s),c.rgb(0.356f64,0.3875f64,0.7183666666666667f64)) &&
        close(sample(grade().take(3),s),c.rgb(0.40976f64,0.417635f64,0.5003516666666666f64));
}
fn test_oklab_correction_mixes_the_two_rows_and_skips_the_disabled_hue()->Bool {
    let color=sample(grade(),c.rgb(0.2f64,0.45f64,0.6f64));
    return close(color,c.rgb(0.43065859017918584f64,0.41604567860471875f64,0.46153596717185547f64)) &&
        stack(grade()).fold(fn(s)=>length(s.steps)==4,fn(e)=>false);
}
fn swap(replacements:List<json.Member>)->json.Json {
    return op("swatchReplace",[f.pair("replacements",json.object(replacements))]);
}
fn test_byte_exact_literal_replacement_rejects_a_case_duplicate()->Bool {
    let red=f.pair("#ff8800",json.text("#ffcc44"));
    let other=f.pair("#FF8800",json.text("#111111"));
    let color=sample([swap([red])],pixel.swatch(0xff8800));
    return close(color,pixel.swatch(0xffcc44)) && stack([swap([red,other])]).fold(fn(s)=>false,fn(e)=>true);
}
fn fails(steps:List<json.Json>)->Bool {return stack(steps).fold(fn(s)=>false,fn(e)=>true);}
fn test_duplicate_ids_invalid_directions_and_disabled_broken_steps_do_not_silently_pass()->Bool {
    let a=op("hue",[number("degrees","180"),f.pair("id",json.text("turn"))]);
    let b=op("channelMix",[f.pair("matrix",json.array([vector("1","0","1")]))]);
    let broken=op("contrast",[number("factor","-1"),f.pair("enabled",json.boolean(false))]);
    return fails([a,a]) && fails([b]) && fails([broken]) && fails([op("paletteRemap",[])]);
}
fn palette(pattern:String,amount:String)->Result<c.Palette,String> {
    let dither=json.object([f.pair("pattern",json.text(pattern)),number("strength",amount)]);
    let colors=json.array([json.text("#013355"),json.text("#ff0000"),vector("1","0","0"),json.text("#223344")]);
    let reserved=json.array([json.text("#223344")]);
    return settings.palette(json.object([f.pair("palette",colors),f.pair("reserved",reserved),f.pair("dither",dither)]));
}
fn checker(p:c.Palette)->Bool {
    return p.count==2 && p.packed==[0x013355,0xff0000,0x223344] && p.amount==0.5f64 &&
        p.width==2 && p.height==2 && p.ranks==[0.25,0.75,0.75,0.25];
}
fn test_checker_palette_deduplicates_normalized_and_hex_swatches_before_reserving()->Bool {
    return palette("checker","0.5").fold(fn(p)=>checker(p),fn(e)=>false);
}
fn bayer(p:c.Palette,amount:f64)->Bool {
    return p.width==4 && p.height==4 && p.amount==amount &&
        p.ranks==[0.03125,0.53125,0.15625,0.65625,0.78125,0.28125,0.90625,0.40625,
            0.21875,0.71875,0.09375,0.59375,0.96875,0.46875,0.84375,0.34375];
}
fn test_bayer_and_disabled_dither_share_original_rank_tiles_but_differ_in_amount()->Bool {
    return palette("bayer","1").fold(fn(p)=>bayer(p,1f64),fn(e)=>false) &&
        palette("none","1").fold(fn(p)=>bayer(p,0f64),fn(e)=>false) &&
        palette("checker","2").fold(fn(p)=>false,fn(e)=>true);
}
fn axis(origin:json.Json)->json.Json {
    return op("axis",[f.pair("axis",vector("3","0","4")),f.pair("origin",origin)]);
}
fn direction(m:mat.Mask)->Bool {
    return !m.world && m.mode==0 && m.axis==r.point(0.6f64,0f64,0.8f64) && g.abs(m.offset+4.4f64)<1e-12f64;
}
fn test_axis_origin_is_subtracted_after_normalization_and_defaults_to_rest_space()->Bool {
    let a=region.prepare(Some(axis(vector("2","0","4"))),None);
    let bad=region.prepare(Some(axis(json.array([]))),None);
    return a.fold(fn(m)=>m.surface.fold(fn(q)=>direction(q),fn(unit)=>false),fn(e)=>false) &&
        bad.fold(fn(m)=>false,fn(e)=>true);
}
fn queryMask(key:json.Json)->json.Json {
    let path=json.array([json.text("bands"),key,json.text("wet")]);
    return op("query",[f.pair("field",json.text("world/rain")),f.pair("path",path),number("fallback","0.25")]);
}
fn fallback(m:mat.Mask)->Bool {
    return m.world && m.source.fold(fn(q)=>masks.sample(q,r.zero(),0f64)==Some(0.25f64),fn(unit)=>false);
}
fn test_query_mask_keeps_a_numeric_index_and_its_fallback_in_world_space()->Bool {
    let p=region.prepare(Some(queryMask(json.number("1"))),None);
    return p.fold(fn(m)=>m.surface.fold(fn(s)=>fallback(s),fn(unit)=>false) &&
        m.screen.fold(fn(row)=>row.path==["bands","1","wet"],fn(unit)=>false),fn(e)=>false);
}
fn test_negative_or_fractional_query_indices_and_unsupported_masks_are_rejected()->Bool {
    let a=region.prepare(Some(queryMask(json.number("-1"))),None);
    let b=region.prepare(Some(queryMask(json.number("1.5"))),None);
    let c1=region.prepare(Some(op("other",[])),None);
    return a.fold(fn(m)=>false,fn(e)=>true) && b.fold(fn(m)=>false,fn(e)=>true) &&
        c1.fold(fn(m)=>false,fn(e)=>true);
}
