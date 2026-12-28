module Studio.RenderSplatPresets;

import "rig.ink" as r;
import "render_effect_births.ink" as births;
import "splats_fields.ink" as splat;

// src/kit/pam-splat-fields.js at ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// These are defaults for the four independently patchable authored groups.
record Shape {
    kind:String,at:r.Point,extent:r.Point,points:List<r.Point>,
    height:f64,depth:f64,duration:f64,loop:Bool,
}
record Life {clock:births.Clock,fadeIn:f64,fadeOut:f64,}
record Style {paint:splat.Style,opacity:f64,}
record Form {shape:Shape,life:Life,motion:splat.Motion,style:Style,}
pub fn presets()->List<String> {return ["aurora","embers","dust-wall","wake"];}
fn rgb(c:u32)->r.Point {
    return r.point(f64_from_u32(wrapping_shr(c,16)),f64_from_u32(wrapping_shr(c,8)&255),f64_from_u32(c&255));
}
fn life(rate:f64,lo:f64,hi:f64,fadeIn:f64,fadeOut:f64)->Life {
    let clock=births.Clock{..births.defaults(),rate:rate,low:lo,high:hi};
    return Life{clock:clock,fadeIn:fadeIn,fadeOut:fadeOut};
}
fn style(from:u32,to:u32,size:f64,scale:f64,stretch:f64,opacity:f64,glow:Bool,vertical:Bool)->Style {
    let paint=splat.Style{from:rgb(from),to:rgb(to),size:size,endScale:scale,stretch:stretch,
        fixed:vertical,axis:r.identity().y,emissive:glow};
    return Style{paint:paint,opacity:opacity};
}
fn motion()->splat.Motion {
    return splat.Motion{velocity:r.zero(),gravity:r.zero(),spread:r.zero(),wave:r.zero(),frequency:0.5f64,wind:0f64};
}
fn box()->Shape {
    return Shape{kind:"box",at:r.zero(),extent:r.point(1f64,1f64,1f64),points:[],
        height:0.35f64,depth:0.4f64,duration:3f64,loop:false};
}
pub fn defaults()->Form {
    return Form{shape:box(),life:life(32f64,1f64,2f64,0.12f64,0.48f64),motion:motion(),
        style:style(0xffffff,0xffffff,0.06f64,1f64,1f64,0.7f64,false,false)};
}
fn aurora()->Form {
    let route=[r.point(-6f64,2f64,0f64),r.point(-2f64,2.7f64,-1f64),
        r.point(2f64,2.1f64,-2f64),r.point(6f64,2.9f64,-1f64)];
    let shape=Shape{..box(),kind:"ribbon",points:route,height:2.8f64,depth:0.25f64};
    let drift=splat.Motion{..motion(),velocity:r.point(0.04f64,0.07f64,0f64),
        wave:r.point(0.12f64,0.42f64,0.65f64),frequency:0.33f64};
    return Form{shape:shape,life:life(100f64,2f64,4f64,0.3f64,0.5f64),motion:drift,
        style:style(0x63f8bd,0x7868ee,0.078f64,1f64,7f64,0.23f64,true,true)};
}
fn embers()->Form {
    let shape=Shape{..box(),extent:r.point(2f64,0.6f64,1.4f64)};
    let drift=splat.Motion{..motion(),velocity:r.point(0.2f64,0.85f64,0.12f64),
        spread:r.point(0.56f64,0.64f64,0.54f64),wind:0.48f64};
    return Form{shape:shape,life:life(45f64,0.7f64,2.4f64,0.12f64,0.48f64),motion:drift,
        style:style(0xffd58e,0xe04318,0.035f64,0.35f64,1.7f64,0.7f64,true,false)};
}
fn dust()->Form {
    let route=[r.point(-5f64,0f64,0f64),r.point(-2f64,0f64,-1.2f64),
        r.point(2f64,0f64,-1f64),r.point(5f64,0f64,0f64)];
    let shape=Shape{..box(),kind:"ribbon",points:route,height:1.5f64,depth:2.2f64};
    let drift=splat.Motion{..motion(),velocity:r.point(0.45f64,0.17f64,0.22f64),
        spread:r.point(0.25f64,0.16f64,0.25f64),wind:0.8f64};
    return Form{shape:shape,life:life(72f64,0.8f64,2.5f64,0.25f64,0.55f64),motion:drift,
        style:style(0xcf9a6d,0x967e71,0.23f64,2.4f64,1.65f64,0.12f64,false,false)};
}
fn wake()->Form {
    let route=[r.point(-4f64,0f64,0f64),r.point(0f64,0.6f64,-2f64),
        r.point(4f64,0.1f64,0f64),r.point(0f64,0.2f64,2f64)];
    let shape=Shape{..box(),kind:"path",points:route,duration:4f64,loop:true};
    let drift=splat.Motion{..motion(),velocity:r.point(0f64,0.19f64,0f64),
        spread:r.point(0.36f64,0.22f64,0.36f64)};
    return Form{shape:shape,life:life(110f64,0.45f64,1.75f64,0.07f64,0.48f64),motion:drift,
        style:style(0xbafdf2,0x4c67ff,0.075f64,0.5f64,2f64,0.65f64,true,false)};
}
pub fn named(name:String)->Result<Form,String> {
    if name=="aurora" {return Ok(aurora());}
    if name=="embers" {return Ok(embers());}
    if name=="dust-wall" {return Ok(dust());}
    if name=="wake" {return Ok(wake());}
    return Err("Unknown splat field preset");
}
