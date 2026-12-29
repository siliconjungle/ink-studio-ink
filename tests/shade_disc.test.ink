module Studio.ShadeDiscTests;

import "../src/rig.ink" as r;
import "../src/js_math.ink" as math;
import "../src/js_number.ink" as number;
import "../src/splat_builder.ink" as builder;
import "../src/render_splats.ink" as render;
import "../src/splats_frames.ink" as frames;
import "../src/shade_ramp.ink" as ramp;
import "shade_fixture.ink" as f;

// The palette is RGB, while the splat's native lane stores red first
// in the low byte. Check it after that transfer and screen projection.
fn draw(colors:List<u32>)->builder.World {
    let b=builder.makeBuilder(1,[0].concat(colors));
    let pigment=builder.swatch(b.settings,4,3f64);
    return builder.finish(builder.disc(b,r.zero(),r.identity().z,0.5f64,0.01f64,pigment));
}
fn pixel(p:render.Projection,s:render.Surface,word:u32,x:u32,y:u32)->u32 {
    let dx=f64_from_u32(x)+0.5f64-20f64;
    let dy=f64_from_u32(y)+0.5f64-20f64;
    let amount=render.gaussian(p.q,dx,dy,s.alpha);
    let opacity=render.opacity(amount,s,false);
    if !p.valid || opacity<0.004f64 {return 0;}
    let red=number.uint32(number.round(f64_from_u32(word&255)*opacity));
    let green=number.uint32(number.round(f64_from_u32(wrapping_shr(word,8)&255)*opacity));
    let blue=number.uint32(number.round(f64_from_u32(wrapping_shr(word,16)&255)*opacity));
    return red*65536+green*256+blue;
}
fn frame(w:builder.World)->List<u32> {
    let first=frames.triple(w.data,4);
    let rest=frames.triple(w.data,8);
    let focal=20f64/math.tan(19f64*r.pi()/180f64);
    let covariance=render.covariance(first,rest,r.point(0f64,0f64,-5f64),r.identity(),40f64,40f64,focal,false);
    let s=render.Surface{alpha:frames.value(w.data,3),projection:0f64,crisp:true,body:false};
    let p=render.project(covariance,0.15f64,s,true);
    let word=number.uint32(frames.value(w.data,7));
    var pixels:Buffer<u32>=Buffer.empty();
    for y in 0..40 {
        for x in 0..40 {pixels=pixels.push(pixel(p,s,word,x,y));}
    }
    return pixels.freeze();
}
fn test_seven_step_bake_drives_a_native_disc_over_black()->Bool {
    let json=f.json("{\"stops\":[{\"at\":0,\"paint\":{\"preset\":\"blue\"}},{\"at\":1,\"paint\":{\"preset\":\"yellow\"}}]}");
    let painted=ramp.bakeRamp(ramp.Source.Document(json),f.json("{\"steps\":7}"));
    let colors=painted.fold(fn(g)=>g.hex,fn(e)=>[]);
    let disc=draw(colors);
    let rgb=frame(disc);
    return length(rgb.filter(fn(word)=>word>0))>0 && length(rgb)==1600 && disc.count==1 && disc.issue==None &&
        disc.palette.at_or(4,0)==0x38745a && disc.data.at_or(7,0.0)==5927992.0 && rgb.at_or(820,0)==0x377359 &&
        length(rgb.filter(fn(word)=>word==0x377359))==332 && length(rgb.filter(fn(word)=>word==0))==1168;
}
