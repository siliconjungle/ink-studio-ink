module Studio.RenderStageStackTests;

import "../src/render_stage_stack.ink" as look;
import "../src/render_stage_pixels.ink" as frames;
import "../src/render_color_stages.ink" as c;
import "../src/pixel_look.ink" as pixel;
import "../src/portcolor_noise.ink" as noise;
import "../src/render_grid.ink" as image;
import "../src/rig.ink" as r;

// Slate Crossing scene.js frameGrade and colorLooks at e1d8ce65. Feed each
// look into ee23e527 RenderStages and rendering/color-stages.js. References
// below combine the uploaded 625x25 byte table with renderStageLut's eight
// taps and, on the last look, the original PixelLook prepared palette.
fn channel(stops:List<c.Stop>,strength:f64)->List<pixel.Step> {
    let curves=pixel.Curves{channels:stops,ramp:[]};
    return [pixel.step("saturation",strength),pixel.Step{..pixel.step("curves",1f64),curves:curves}];
}
fn overcast()->List<pixel.Step> {
    return channel([
        c.stop(0f64,c.rgb(0f64,0f64,0f64)),
        c.stop(0.12f64,c.rgb(0.118f64,0.134f64,0.157f64)),
        c.stop(0.28f64,c.rgb(0.264f64,0.302f64,0.331f64)),
        c.stop(0.54f64,c.rgb(0.521f64,0.557f64,0.57f64)),
        c.stop(0.78f64,c.rgb(0.777f64,0.79f64,0.795f64)),
        c.stop(1f64,c.rgb(1f64,1f64,1f64))],0.84f64);
}
fn amber()->List<pixel.Step> {
    return channel([
        c.stop(0f64,c.rgb(0f64,0f64,0f64)),
        c.stop(0.13f64,c.rgb(0.139f64,0.137f64,0.151f64)),
        c.stop(0.35f64,c.rgb(0.41f64,0.365f64,0.316f64)),
        c.stop(0.6f64,c.rgb(0.662f64,0.625f64,0.553f64)),
        c.stop(0.83f64,c.rgb(0.871f64,0.846f64,0.786f64)),
        c.stop(1f64,c.rgb(1f64,1f64,0.973f64))],0.88f64);
}
fn wash()->List<pixel.Step> {
    let transfer=pixel.Curves{channels:[],ramp:[
        c.stop(0f64,pixel.swatch(0x050810)),
        c.stop(0.075f64,pixel.swatch(0x151d2c)),
        c.stop(0.2f64,pixel.swatch(0x303d50)),
        c.stop(0.36f64,pixel.swatch(0x586765)),
        c.stop(0.54f64,pixel.swatch(0x8c8876)),
        c.stop(0.75f64,pixel.swatch(0xc7b393)),
        c.stop(1f64,pixel.swatch(0xfff1d1))]};
    return [pixel.Step{..pixel.step("curves",1f64),amount:0.57f64,curves:transfer}];
}
fn paint()->List<pixel.Step> {
    return [pixel.step("saturation",0.87f64),pixel.Step{..pixel.step("contrast",1.06f64),pivot:0.35f64}];
}
fn inks()->List<u32> {
    return [
        0x060911,0x111722,0x1b232e,0x253443,0x304255,0x40546a,0x52677d,0x66798d,
        0x80919e,0xa2aeb3,0x202820,0x2b3325,0x363e2e,0x414a34,0x4d5739,0x5c653e,
        0x697144,0x797e50,0x8d8e59,0xa1a16a,0x282324,0x373030,0x484038,0x5a5042,
        0x6b5d4b,0x7a6a56,0x8b7860,0x9f8870,0xb6a38a,0x3d4344,0x535d61,0x687171,
        0x7d8480,0x96988f,0xb5b3a5,0xc8c0ab,0xdbd0b5,0xeadebf,0xf4e9ce,0x3b2430,
        0x533443,0x714450,0x895560,0xa37269,0x90653b,0xb38448,0xd0a65d,0xf6dc91];
}
fn policy()->c.Policy {
    // The displayed rectangle samples only these six entries of p73's
    // original 32 by 32 blueNoise({seed:5412}) tile, rows 0 and 1.
    let taps:List<u32>=[493,593,697,220,1011,429];
    let ranks=taps.map(fn(v)=>f32_from_f64(noise.threshold(f64_from_u32(v),32f64,32f64)));
    let p=c.Palette{count:48,packed:inks(),width:3,height:2,ranks:ranks,amount:0.36f64};
    return c.Policy{palette:p,weight:1f64,masked:false};
}
fn upload(id:u32,policies:List<c.Policy>)->c.Upload {
    let rule=c.Active{id:id,weight:1f64,stackAmount:1f64};
    let group=c.FrameRule{stack:rule,mask:None,order:0f64,selected:false};
    return c.Upload{..c.defaults(),planned:true,frames:[group],palettes:policies};
}
fn source(steps:List<pixel.Step>,policies:List<c.Policy>)->Result<look.Source,String> {
    return look.prepare(look.book([steps]),upload(0,policies),3,2);
}
fn coordinates()->c.Camera {
    return c.Camera{eye:r.zero(),view:r.identity(),near:0f64,far:1f64,x:1f64,y:1f64,ortho:false};
}
fn capture()->List<u32> {return [0,0x4080c0,0x998877,0xff0000,0x00ff00,0x0000ff];}
fn fixture()->image.Frame {return image.Frame{w:3,h:2,pixels:capture(),alpha:true};}
fn picked(s:look.Source)->List<u32> {
    var result:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for word in capture() {
        let p=c.Pixel{x:rem_or(i,3,0),y:1-quot_or(i,3,0),depth:1f64,color:c.unpack(word)};
        result=result.push(c.litWord(look.preview(s,p,coordinates())));
        i=i+1;
    }
    return result.freeze();
}
fn test_original_paint_is_a_bypass()->Bool {
    return look.prepare(look.book([]),c.defaults(),3,2).fold(fn(s)=> !s.stages.active &&
        !s.stages.post && picked(s)==[0xff000000,0xff4080c0,0xff998877,0xffff0000,0xff00ff00,0xff0000ff],fn(e)=>false);
}
fn test_overcast_uses_each_channel_at_its_own_coordinate()->Bool {
    return source(overcast(),[]).fold(fn(s)=>picked(s)==[
        0xff000000,0xff5886b6,0xff9d8c75,0xffdf0706,0xff1ded16,0xff100ee2],fn(e)=>false);
}
fn test_amber_light_keeps_the_warm_highlight()->Bool {
    return source(amber(),[]).fold(fn(s)=>picked(s)==[
        0xff000000,0xff4487c7,0xff8b8d88,0xffdc0505,0xff14f312,0xff0b0aef],fn(e)=>false);
}
fn test_ink_wash_transforms_exact_black_before_presentation()->Bool {
    return source(wash(),[]).fold(fn(s)=> !s.stages.blackStable && picked(s)==[
        0xff090503,0xff5f84a3,0xff848680,0xff931b15,0xff44bc51,0xff353297],fn(e)=>false);
}
fn painted()->List<u32> {return [0xff110906,0xff4884b3,0xff9e9180,0xff433425,0xff598e8d,0xff504471];}
fn test_painted_palette_applies_both_transfers_before_the_rank_lookup()->Bool {
    return source(paint(),[policy()]).fold(fn(s)=>picked(s)==painted(),fn(e)=>false);
}
fn stored(words:List<u32>)->Bool {
    return length(words)==15625 && words.at_or(0,0)==0xff000000 && words.at_or(12,0)==0xff000075 &&
        words.at_or(122,0)==0xff2c05dd && words.at_or(1511,0)==0xff65176f && words.at_or(15624,0)==0xffffffff;
}
fn displayed(display:look.Display)->Bool {
    let words=display.post.tables.at_or(0,c.StagePage{offset:0,words:[]}).words;
    let data=frames.Scene{color:fixture(),camera:coordinates(),depth:[]};
    return stored(words) && frames.present(display.post,data,3,2).fold(fn(out)=>out.pixels==painted(),fn(e)=>false);
}
fn full()->Result<Bool,String> {
    let s=source(paint(),[policy()])?;
    let display=look.bake(s)?;
    return Ok(displayed(display));
}
fn test_a_complete_painted_frame_matches_the_original_lattice_and_output()->Bool {
    return full().fold(fn(ok)=>ok,fn(e)=>false);
}
fn traced(s:look.Source)->Bool {
    let trace=look.trace(s,r.zero(),c.unpack(0x4080c0));
    let delta=c.diff(trace.rgb,c.rgb(0.6364526464180442f64,0.5196824298346788f64,0.37160348583877995f64));
    return length(trace.contributions)==1 && c.weighted(delta,delta)<1e-21f64 &&
        c.litWord(trace.rgb)!=picked(s).at_or(1,0);
}
fn test_trace_reports_unrounded_stack_color_before_table_filtering()->Bool {
    return source(wash(),[]).fold(fn(s)=>traced(s),fn(e)=>false);
}
fn test_invalid_stack_slot_and_indexed_remap_are_not_display_transfers()->Bool {
    let bad=look.prepare(look.book([paint()]),upload(1,[]),3,2);
    let indexed=source([pixel.step("paletteRemap",1f64)],[]);
    return bad.fold(fn(s)=>false,fn(e)=>true) && indexed.fold(fn(s)=>false,fn(e)=>true);
}
