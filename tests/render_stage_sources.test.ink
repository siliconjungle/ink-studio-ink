module Studio.RenderStageSourcesTests;

import "std:json" as json;
import "render_look_fixture.ink" as f;
import "render_effect_fixture.ink" as stamps;
import "render_field_fixture.ink" as fields;
import "../src/render_stage_scene.ink" as scene;
import "../src/render_stage_driver.ink" as driver;
import "../src/render_stage_settings.ink" as settings;
import "../src/render_stage_stack.ink" as look;
import "../src/render_stage_material.ink" as mat;
import "../src/render_effect_context.ink" as bank;
import "../src/render_color_stages.ink" as c;
import "../src/render_shadow_art.ink" as art;

// Studio ee23e527e767bd90a47edc8a817c6774dbfd7a83 SplatEffects.context
// with the ash, film and cloud sources in render_field_fixture, then
// rendering/color-stages.create().upload(world,"",false,false). Each
// rule reads its own raw JSON mask at the same seven anim.base points.
fn numbers(values:List<String>)->json.Json {return json.array(values.map(fn(x)=>f.number(x)));}
fn kind(name:String)->json.Member {return f.pair("type",json.text(name));}
fn linear()->json.Member {return f.pair("interpolation",json.text("linear"));}
fn field(name:String,channel:String)->json.Json {
    return json.object([kind("field"),linear(),f.pair("field",json.text(name)),f.pair("channel",json.text(channel))]);
}
fn texture()->json.Json {
    let bytes=numbers(["255","0","0","255","0","255","0","128","0","0","255","0","127","127","127","192"]);
    let grid=json.object([f.pair("width",f.number("2")),f.pair("height",f.number("2")),f.pair("frames",json.array([bytes]))]);
    return json.object([kind("texture"),linear(),f.pair("channel",json.text("luminance")),f.pair("raster",grid),
        f.pair("scale",numbers(["2","2"])),f.pair("offset",numbers(["-1","-1"]))]);
}
fn strip()->json.Json {
    let rows=json.array([json.text(".1"),json.text("21")]);
    let a=json.object([f.pair("rows",rows),f.pair("alpha",numbers(["255","128","255","64"])),
        f.pair("duration",f.number("0.125"))]);
    let slots=json.array([f.number("2"),f.number("1"),json.null(),f.number("0")]);
    let b=json.object([f.pair("slots",slots),f.pair("alpha",numbers(["32","96","192","240"])),
        f.pair("duration",f.number("0.5"))]);
    return json.object([f.pair("width",f.number("2")),f.pair("height",f.number("2")),
        f.pair("frames",json.array([a,b])),f.pair("wrap",json.boolean(true)),
        f.pair("size",numbers(["2","2"])),f.pair("phase",f.number("0.125"))]);
}
fn indexed()->json.Json {return json.object([kind("indexed"),linear(),f.pair("raster",strip())]);}
fn rule(stage:String,saturation:Bool,amount:String,order:String,weight:String,mask:json.Json)->json.Json {
    let key=if saturation {"factor"} else {"stops"};
    let op=json.object([kind(if saturation {"saturation"} else {"exposure"}),f.pair(key,f.number(amount))]);
    let stack=json.object([f.pair("name",json.text(stage)),f.pair("steps",json.array([op]))]);
    return json.object([f.pair("stage",json.text(stage)),f.pair("stack",stack),f.pair("mask",mask),
        f.pair("order",f.number(order)),f.pair("weight",f.number(weight))]);
}
fn entries()->Result<List<driver.Entry>,String> {
    let ash=field("ash","warm");
    let paint=rule("material",false,"0.5","0","0.6",ash);
    let light=rule("lit",false,"0.75","2","0.4",ash);
    let image=rule("material",true,"0","1","0.5",texture());
    let wet=rule("material",false,"-0.5","3","0.65",field("film","ink"));
    let fog=rule("lit",true,"1.5","1","0.3",field("cloud","mist"));
    return scene.entries(json.array([paint,image,wet,rule("lit",false,"-0.5","0","0.8",indexed()),fog,light]));
}
fn prepared()->Result<driver.Prepared,String> {
    let f0=stamps.populated()?;
    let ctx=fields.context(f0)?;
    let rows=entries()?;
    return driver.prepareIn(rows,scene.neutral(),ctx,settings.resources());
}
fn display()->Result<look.Source,String> {
    let compiled=prepared()?;
    let frame:Buffer<f32>=buffer_fill(112,0.0);
    let w=mat.World{..mat.world(7,frame.freeze()),rest:Some(fields.world().data)};
    return driver.display(compiled.plan,w,art.unnamed(),c.defaults(),7,1);
}
fn expected()->List<u32> {
    return [
        0x3c8ca000,0xba89c000,0xbc9de000,0x3f800000,
        0x3c8ca000,0xba89c000,0xbc9de000,0x40000000,
        0xbc510000,0xbcae2000,0xbcf3e000,0x40400000,
        0x3a722000,0x3ac9c000,0x3b0d4000,0x40800000,
        0xbc778000,0xbd4d8000,0xbdaea000,0x40a00000,
        0x3c47e000,0xbc782000,0xbd2e0000,0x40c00000,
        0x00000000,0x00000000,0x00000000,0x40e00000];
}
fn test_raw_texture_and_projected_signal_masks_share_the_live_material_upload()->Bool {
    return display().fold(fn(s)=>s.stages.surfaces.rows.take(28)==expected(),fn(e)=>false);
}
fn taps(s:look.Source,i:u32)->List<u32> {
    let indices:List<u32>=[12,122,1511];
    return indices.map(fn(k)=>c.litWord(look.previewLit(s,i,c.lattice(k))));
}
fn exact(s:look.Source)->Bool {
    return length(s.stages.surfaces.groups)==7 &&
        taps(s,1)==[0xff000096,0xff2a00ff,0xff791286] &&
        taps(s,2)==[0xff00008d,0xff2d00ff,0xff741680] &&
        taps(s,3)==[0xff000066,0xff2000ba,0xff54105d] &&
        taps(s,4)==[0xff00007e,0xff2a00e7,0xff691573] &&
        taps(s,5)==[0xff00007d,0xff2300e5,0xff650f70] &&
        taps(s,6)==[0xff000084,0xff2b00f1,0xff6d1578] &&
        taps(s,7)==[0xff000064,0xff2100b7,0xff53115b];
}
fn test_animated_slot_zero_and_three_dimensional_coverage_choose_seven_lit_tables()->Bool {
    return display().fold(fn(s)=>exact(s),fn(e)=>false);
}
fn warm(ctx:bank.Context,name:String,channel:String)->Bool {
    return bank.bind(ctx,name,channel,0f64).fold(fn(row)=>row.reused,fn(e)=>false);
}
fn test_all_used_sources_remain_cached_and_another_channel_uses_the_same_frame()->Bool {
    return prepared().fold(fn(p)=>warm(p.context,"ash","warm") && warm(p.context,"ash","frost") &&
        warm(p.context,"film","ink") && warm(p.context,"cloud","mist") && warm(p.context,"cloud","fire"),
        fn(e)=>false);
}
fn test_a_named_mask_does_not_quietly_fall_back_to_empty_space()->Bool {
    let empty=bank.Context{entries:[],grade:None};
    return entries().fold(fn(rows)=>driver.prepareIn(rows,scene.neutral(),empty,settings.resources()).fold(
        fn(plan)=>false,fn(e)=>true),fn(e)=>false);
}
