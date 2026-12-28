module Studio.RenderStageSceneTests;

import "std:json" as json;
import "render_scene_fixture.ink" as tones;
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
