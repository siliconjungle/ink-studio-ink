module Studio.AsciiOriginalTests;
import "../src/porttype_ascii.ink" as a;
import "../src/rig.ink" as r;

// Direct fixtures from ee23e527 tests/ascii.test.js. RGB digests include
// every output channel. Atlas coordinates are top-down, six by eight.
fn digest(bytes:List<u32>)->u32 {
    var h:u32=2166136261;
    for value in bytes {h=(h ^ value)*16777619;}
    return h;
}
fn test_original_repertoire()->Bool {
    let atlas=a.atlas(a.circles());
    let layout=a.layout(atlas);
    let letters=a.characters(atlas);
    var marks:u32=0;
    for ch in letters {
        if ch=="@" || ch=="░" || ch=="⣿" {marks=marks+1;}
    }
    return atlas.counts==[95,254,256,49] && length(letters)==length(atlas.codes) &&
        marks==3 && length(atlas.pixels)==layout.width*atlas.height && a.sets()==["ascii","symbols","braille","blocks"];
}
fn shape(d:a.Drawing)->Bool {
    return d.cols==1 && d.rows==1 && d.text=="k" && d.glyph==[75] &&
        d.fg==[1] && d.bg==[0] && digest(d.rgb)==3440719683;
}
fn test_original_shape_matches_left_half()->Bool {
    let atlas=a.atlas(a.circles());
    let bytes:List<u32>=buffer_fill(144,0).freeze().map_indexed(fn(i)=>fn(v)=>if rem_or(i,18,0)<9 {255} else {0});
    let pic=a.picture(6,8,bytes);
    let opts=a.Options{..a.defaults(),g:1f64,px:1,pal:Some([0,0xffffff])};
    let draw=a.prepare(atlas,pic,opts).fold(fn(p)=>a.drawPrepared(p,pic),fn(e)=>Err(e));
    let id=draw.fold(fn(d)=>d.glyph.at_or(0,0),fn(e)=>0);
    let offset=quot_or(id,64,0)*8*384+rem_or(id,64,0)*6;
    var left:u32=0;
    var right:u32=0;
    for y in 0..8 {
        for x in 0..6 {
            if atlas.pixels.at_or(offset+y*384+x,0)>127 {
                if x<3 {left=left+1;} else {right=right+1;}
            }
        }
    }
    return left>right*2 && left==10 && right==2 && draw.fold(fn(d)=>shape(d),fn(e)=>false);
}
fn shaded(x:a.Drawing)->Bool {
    return x.cols==4 && x.rows==2 && x.glyph==[0,0,56,56,0,0,56,56] &&
        x.fg==[1,1,3,3,1,1,3,3] && x.bg==[0,0,2,2,0,0,2,2] && digest(x.rgb)==2673611717;
}
fn test_original_shading_uses_palette()->Bool {
    let color:List<u32>=[80,120,200];
    let bytes=buffer_fill(1152,0).freeze().map_indexed(fn(i)=>fn(v)=>
        if rem_or(i,72,0)<36 {0} else {color.at_or(rem_or(i,3,0),0)});
    let pal:List<u32>=[0,0x2a3c64,0x5078c8,0xa0c0f0];
    let d=a.draw(a.picture(24,16,bytes),a.Options{..a.defaults(),g:1f64,px:1,pal:Some(pal)});
    let text=d.fold(fn(x)=>x.text,fn(e)=>"");
    return string_byte_at(text,0)==Some(32) && text=="  XX\n  XX" &&
        d.fold(fn(x)=>shaded(x),fn(e)=>false);
}
fn test_original_dab_bits()->Bool {
    return a.setOf(0)== -1f64 && a.setOf(2048)==0f64 && a.setOf(2048+4096)==1f64 &&
        a.setOf(2048+16384)==2f64 && a.setOf(2048+4096+16384+8192+32768)==3f64;
}
fn test_grow_hold_and_withdraw()->Bool {
    let p=r.point(1f64,2f64,3f64);
    let z=a.zone(p,10f64,a.Timing{t0:1f64,grow:2f64,hold:Some(1f64),back:1f64,soft:2f64});
    let onset=a.at(z,1f64)==Some(a.Sphere{center:p,radius:-2f64}) &&
        a.at(z,1.5f64)==Some(a.Sphere{center:p,radius:-0.125f64});
    let full=a.at(z,3f64)==Some(a.Sphere{center:p,radius:10f64}) && a.at(z,4f64)==a.at(z,3f64);
    let fading=a.at(z,4.5f64)==Some(a.Sphere{center:p,radius:4f64}) && a.at(z,5f64)==None && a.at(z,5.5f64)==None;
    return a.at(z,0.5f64)==None && onset && full && fading;
}
fn test_follow_absolute_time_and_distinguish_zero_hold()->Bool {
    let p=r.point(2f64,4f64,6f64);
    let held=a.zone(p,3f64,a.Timing{..a.timing(),grow:1.5f64,soft:0.5f64});
    let moving=a.zone(p,6f64,a.Timing{..a.timing(),hold:Some(0f64),grow:0f64,soft:0f64});
    let now=a.atWith(moving,3f64,fn(t)=>r.point(t,0f64-t,t*t));
    let delayed=a.Zone{..moving,t0:2f64};
    let still=held.back==1.5f64 && a.at(held,10f64)==Some(a.Sphere{center:p,radius:3f64});
    let defaults=moving.grow==2f64 && moving.back==2f64 && moving.soft==3f64;
    let follows=now==Some(a.Sphere{center:r.point(3f64,-3f64,9f64),radius:1.5f64}) &&
        a.atWith(delayed,3f64,fn(t)=>r.point(t,0f64-t,t*t))==now;
    return still && defaults && follows && a.at(moving,4f64)==None && a.at(moving,-1f64)==None;
}

// A larger original CPU draw with a clipped right edge. Check the same
// last strip through the raw font and the retained one-bit plan.
fn largePicture()->a.Picture {
    let values:List<u32>=buffer_fill(24576,0).freeze().map_indexed(fn(i)=>fn(v)=>
        (i*11+3+wrapping_shr(i,7)*19)&255);
    return a.picture(128,64,values);
}
fn colored()->a.Options {
    let pal:List<u32>=[0,0x12324f,0x1e674f,0x89437f,0x7c4d39,0x6b81bd,0xdfb547,0xb4adcd,0xf5eccf,0xffffff];
    return a.Options{..a.defaults(),pal:Some(pal)};
}
fn checkFrame(d:a.Drawing)->Bool {
    return d.cols==11 && d.rows==4 && d.w==128 && d.h==64 && length(d.rgb)==24576 &&
        d.text=="h[SSe)hh[SY\nC6XS)&Y[`S%\n`X4+&Y.6X%7\n7%\\hY.SX4h." &&
        digest(d.glyph)==3758279168 && digest(d.fg)==1447089912 && digest(d.bg)==4186509755 &&
        digest(d.rgb)==101439329 && digest(d.rgb.take(6144))==99322369;
}
fn checkLast(source:a.Surface,plan:a.Plan)->Result<Bool,String> {
    let picture=largePicture();
    let frame=a.drawPrepared(plan,picture)?;
    let last=a.drawRow(plan,picture,3)?;
    let raw=a.render(source,plan.grid,last.cells,plan.settings.pal,3f64,48f64,16);
    return Ok(checkFrame(frame) && !raw.invalid && last.top==48 && last.height==16 &&
        last.rgb==raw.bytes && raw.bytes==frame.rgb.drop(18432) && digest(raw.bytes)==568851229);
}
fn test_original_large_drawing_and_raw_font_strip()->Bool {
    let atlas=a.atlas(a.circles());
    let source=a.Surface{pixels:atlas.pixels,width:384f64,per:64f64};
    let plan=a.prepare(atlas,largePicture(),colored());
    return plan.fold(fn(p)=>checkLast(source,p).fold(fn(v)=>v,fn(e)=>false),fn(e)=>false);
}

// Mark isolated lights on both sides of band boundaries and in the
// clipped final column. The original only promotes a light above peak.
fn markedPicture()->a.Picture {
    let sites:List<u32>=[0,11,12,26,53,74,96,109,127,1931,2048,2063,2982,3408,4095,4096,
        4159,5176,6143,6181,6747,8102,8191];
    var flags:Buffer<u32>=buffer_fill(8192,0);
    var rgb:Buffer<u32>=buffer_fill(24576,0);
    for site in sites {
        let color:Vec3<u32>=if (site&1)==0 {vec3(250,210,40)} else {vec3(92,179,247)};
        flags=flags.set(site,1);
        rgb=rgb.set(3*site,color.x).set(3*site+1,color.y).set(3*site+2,color.z);
    }
    return a.Picture{..a.picture(128,64,rgb.freeze()),detail:flags.freeze()};
}
fn test_original_sparse_lights_across_bands()->Bool {
    let result=a.draw(markedPicture(),colored());
    return result.fold(fn(d)=>d.cols==11 && d.rows==4 && digest(d.glyph)==1095655078 &&
        digest(d.fg)==2567841632 && digest(d.bg)==2614092085 && digest(d.rgb)==3408578281,fn(e)=>false);
}
