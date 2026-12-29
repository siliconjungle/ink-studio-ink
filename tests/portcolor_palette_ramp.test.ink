module Studio.PaletteRampTests;
import "../src/portcolor_palette_ramp.ink" as p;
import "../src/portcolor_palette_controls.ink" as d;
import "../src/portcolor_palette_colors.ink" as c;
import "../src/js_math.ink" as math;

fn at(v:Result<p.Program,String>,seconds:f64)->Result<p.Frame,String> {
    return v.fold(fn(q)=>p.frame(q,seconds),fn(e)=>Err(e));
}
fn paint(v:Result<p.Program,String>,seconds:f64,t:f64)->List<f64> {
    let result=at(v,seconds).fold(fn(f)=>p.sample(f,t),fn(e)=>Err(e));
    return result.fold(fn(rgb)=>rgb,fn(e)=>[]);
}
fn index(v:Result<p.Program,String>,t:f64)->Result<u32,String> {
    return v.fold(fn(q)=>p.index(q.first,t),fn(e)=>Err(e));
}
fn near(a:List<f64>,b:List<f64>)->Bool {
    return length(a)==3 && length(b)==3 && math.abs(a.at_or(0,0f64)-b.at_or(0,0f64))<1e-7f64 &&
        math.abs(a.at_or(1,0f64)-b.at_or(1,0f64))<1e-7f64 && math.abs(a.at_or(2,0f64)-b.at_or(2,0f64))<1e-7f64;
}
fn test_two_way_spectrum_and_no_repeated_turn_band()->Bool {
    let full=p.ramp(d.definition("spectrum",[]));
    let reverse=p.ramp(d.definition("spectrum",[d.pair("hue",1f64/3f64,-1f64/3f64)]));
    let bands=p.ramp(d.Definition{..d.definition("spectrum",[]),steps:Some([6])});
    let raster=bands.fold(fn(q)=>p.raster(q,6,3,0f64),fn(e)=>Err(e));
    let bytes=raster.map(fn(q)=>q.rgb).fold(fn(v)=>v,fn(e)=>[]);
    let row:List<u32>=[255,0,0,255,255,0,0,255,0,0,255,255,0,0,255,255,0,255];
    return near(paint(full,0f64,0f64),[1f64,0f64,0f64]) &&
        near(paint(full,0f64,1f64/3f64),[0f64,1f64,0f64]) && near(paint(full,0f64,2f64/3f64),[0f64,0f64,1f64]) &&
        near(paint(full,0f64,1f64),[1f64,0f64,0f64]) && near(paint(reverse,0f64,0.5f64),[1f64,0f64,0f64]) &&
        near(paint(reverse,0f64,1f64),[0f64,0f64,1f64]) && bytes==row.concat(row).concat(row) &&
        bands.map(fn(q)=>q.first.outputPalette.map(fn(rgb)=>c.packed(rgb)))==Ok([0xff0000,0xffff00,0x00ff00,0x00ffff,0x0000ff,0xff00ff]);
}
fn test_primary_stops_accent_and_limited_output()->Bool {
    let accent=c.rgb(0x28a796);
    let base=d.definition("primary",[d.color("accent",accent),d.scalar("accentAt",0.7f64)]);
    let smooth=p.ramp(base);
    let bands=p.ramp(d.Definition{..base,steps:Some([12])});
    let limited=p.ramp(d.Definition{..base,controls:base.controls.concat([d.palette([0,0x28a796,0xffffff])])});
    let mid=paint(smooth,0f64,0.35f64);
    let samples=c.series(32).map(fn(i)=>c.packed(paint(limited,0f64,(f64_from_u32(i)+0.5f64)/32f64)));
    return near(paint(smooth,0f64,0.7f64),accent) && near(paint(smooth,0f64,-1f64),[0f64,0f64,0f64]) &&
        near(paint(smooth,0f64,2f64),[1f64,1f64,1f64]) && near(paint(bands,0f64,0.7f64),accent) &&
        near(paint(bands,0f64,0.99f64),[1f64,1f64,1f64]) &&
        mid.at_or(0,1f64)<accent.at_or(0,0f64) && mid.at_or(1,1f64)<accent.at_or(1,0f64) &&
        mid.at_or(2,1f64)<accent.at_or(2,0f64) &&
        length(samples.filter(fn(i)=>i!=0 && i!=0x28a796 && i!=0xffffff))==0 &&
        length(samples.filter(fn(i)=>i==0x28a796))>0;
}
fn gray()->d.Definition {
    return d.definition("grayscale",[d.palette([0x707070,0xff0000,0xffffff,0x111111,0x707070])]);
}
fn test_grayscale_nearest_and_lightness_measurement()->Bool {
    let nearest=p.ramp(gray());
    let byLight=d.Definition{..gray(),metric:Some("lightness")};
    let light=p.ramp(byLight);
    let result=light.fold(fn(q)=>p.measure(q.first,0.53f64),fn(e)=>Err(e));
    let neutral=nearest.fold(fn(q)=>p.measure(q.first,0.53f64),fn(e)=>Err(e));
    let restricted=p.ramp(d.Definition{..byLight,controls:gray().controls.concat([d.pair("range",0.53f64,0.53f64)])});
    return index(nearest,0.53f64)==Ok(0) && index(light,0.53f64)==Ok(1) &&
        result.map(fn(row)=>row.color)==Ok([1f64,0f64,0f64]) && result.map(fn(row)=>row.gray)==Ok(0.53f64) &&
        result.map(fn(row)=>row.swatchLightness)==Ok(c.lab(c.rgb(0xff0000)).at_or(0,0f64)) &&
        result.map(fn(row)=>row.error==math.abs(row.targetLightness-row.swatchLightness))==Ok(true) &&
        neutral.map(fn(row)=>row.error)==Ok(0.53f64-112f64/255f64) &&
        index(nearest,112f64/255f64)==Ok(0) && index(light,112f64/255f64)==Ok(0) &&
        paint(nearest,0f64,-2f64)==c.rgb(0x111111) && paint(nearest,0f64,2f64)==c.rgb(0xffffff) &&
        index(restricted,0f64)==Ok(1) && index(restricted,1f64)==Ok(1);
}
fn test_gray_report_counts_and_half_open_bands()->Bool {
    let nearest=p.ramp(gray());
    let source=nearest.fold(fn(q)=>p.report(q.first,192),fn(e)=>Err(e));
    let light=p.ramp(d.Definition{..gray(),metric:Some("lightness")});
    let other=light.fold(fn(q)=>p.report(q.first,192),fn(e)=>Err(e));
    let expected=[p.Band{index:3,startPixel:0,endPixel:49},p.Band{index:0,startPixel:49,endPixel:138},
        p.Band{index:2,startPixel:138,endPixel:192}];
    return source.map(fn(r)=>r.swatches.map(fn(row)=>row.pixels))==Ok([89,0,54,49,0]) &&
        source.map(fn(r)=>r.bands)==Ok(expected) &&
        other.map(fn(r)=>r.swatches.map(fn(row)=>row.pixels))==Ok([47,53,46,46,0]) &&
        other.map(fn(r)=>r.bands.map(fn(b)=>b.endPixel))==Ok([46,93,146,192]);
}
fn test_animated_spectrum_loop_and_negative_time()->Bool {
    let base=d.definition("spectrum",[d.pair("hue",0f64,1f64)]);
    let keys=[d.key(0f64,[]),d.key(2f64,[d.pair("hue",1f64,2f64)])];
    let animation=d.Animation{..d.animation(keys),playback:"loop",interpolation:"linear"};
    let track=p.ramp(d.Definition{..base,animation:Some(animation)});
    let bad=d.Animation{..animation,keys:[d.key(0f64,[]),d.key(2f64,[d.pair("hue",0.5f64,1.5f64)])]};
    let invalid=p.ramp(d.Definition{..base,animation:Some(bad)});
    let image=track.fold(fn(q)=>p.raster(q,18,2,1f64),fn(e)=>Err(e));
    let single=at(track,1f64).fold(fn(f)=>p.image(f,18,2),fn(e)=>Err(e));
    return image==single && near(paint(track,0f64,0f64),[1f64,0f64,0f64]) &&
        near(paint(track,2f64/3f64,0f64),[0f64,1f64,0f64]) && near(paint(track,-2f64/3f64,0f64),[0f64,0f64,1f64]) &&
        near(paint(track,2f64,0f64),[1f64,0f64,0f64]) &&
        invalid==Err("Palette field loop endpoints must match or differ by whole hue turns") &&
        at(track,f64_from_bits(0x7ff8000000000000))==Err("Palette field time must be finite");
}
fn test_protected_accent_pingpong_and_step_hold()->Bool {
    let source=d.hex("shadow",["#220000"]);
    let accent=d.hex("accent",["#f9c761"]);
    let highlight=d.hex("highlight",["#ffcccc"]);
    let base=d.Definition{..d.definition("primary",[source,accent,highlight]),steps:Some([5])};
    let update=[d.hex("shadow",["#002244"]),d.hex("accent",["#00ff00"]),d.hex("highlight",["#5093d6"])];
    let keys=[d.key(0f64,[]),d.key(2f64,update)];
    let ping=d.Animation{..d.animation(keys),playback:"pingpong",interpolation:"linear",protect:[d.named("accent")]};
    let track=p.ramp(d.Definition{..base,animation:Some(ping)});
    let step=d.Animation{..d.animation([d.key(0f64,[]),d.key(2f64,[d.hex("shadow",["#0000ff"])])]),interpolation:"step"};
    let held=p.ramp(d.Definition{..base,animation:Some(step)});
    return at(track,3f64).map(fn(f)=>f.outputPalette)==at(track,1f64).map(fn(f)=>f.outputPalette) &&
        paint(track,1f64,0.5f64)==c.rgb(0xf9c761) && paint(track,2f64,0f64)==c.rgb(0x002244) &&
        paint(track,4f64,0f64)==c.rgb(0x220000) && paint(held,1.999f64,0f64)==c.rgb(0x220000) &&
        paint(held,2f64,0f64)==c.rgb(0x0000ff) && paint(held,99f64,0f64)==c.rgb(0x0000ff);
}
fn test_invalid_ranges_steps_and_report_limits()->Bool {
    let program=p.ramp(gray());
    let spectrum=d.definition("spectrum",[]);
    let badWidth=program.fold(fn(q)=>p.report(q.first,4097),fn(e)=>Err(e));
    return badWidth==Err("A grayscale report needs a width from 1 to 4096 pixels") &&
        index(program,f64_from_bits(0x7ff8000000000000))==Err("Palette ramp coordinate must be finite") &&
        p.ramp(d.Definition{..spectrum,steps:Some([49])})==Err("Palette ramp steps must be an integer from 2 to 48") &&
        p.ramp(d.definition("primary",[d.color("accent",c.rgb(0)),d.scalar("accentAt",0f64)]))==Err("Primary accent position must be between 0 and 1") &&
        p.ramp(d.definition("spectrum",[d.pair("hue",0f64,2f64)])).fold(fn(v)=>false,fn(e)=>true) &&
        p.ramp(d.Definition{..gray(),controls:gray().controls.concat([d.pair("range",1f64,0f64)])}).fold(fn(v)=>false,fn(e)=>true);
}
fn test_animated_steps_keep_authored_layout_and_grayscale_sites()->Bool {
    let base=d.definition("primary",[d.color("accent",c.rgb(0xff3300)),d.scalar("accentAt",0.2f64)]);
    let moved=d.animation([d.key(0f64,[]),d.key(1f64,[d.scalar("accentAt",0.8f64)])]);
    let strip=p.ramp(d.Definition{..base,animation:Some(moved),steps:Some([6])});
    let grayBase=d.definition("grayscale",[d.palette([0,0xffffff])]);
    let swap=d.animation([d.key(0f64,[]),d.key(1f64,[d.palette([0xffffff,0])])]);
    let field=p.ramp(d.Definition{..grayBase,metric:Some("lightness"),animation:Some(swap)});
    let measured=at(field,1f64).fold(fn(f)=>p.measure(f,0f64),fn(e)=>Err(e));
    // Slot one remains the authored accent. The fourth interval also
    // lands exactly on the moved accent at 4/5 in the pinned source.
    return paint(strip,1f64,0.2f64)==c.rgb(0xff3300) && paint(strip,1f64,0.8f64)==c.rgb(0xff3300) &&
        near(paint(strip,1f64,0.4f64),[0.38857285972412714f64,0.05221428449328488f64,0f64]) &&
        measured.map(fn(row)=>row.index)==Ok(0) && measured.map(fn(row)=>row.color)==Ok(c.rgb(0xffffff)) &&
        measured.map(fn(row)=>row.error)==Ok(0f64) && measured.map(fn(row)=>row.swatchLightness>0.99f64)==Ok(true);
}
fn primaryKey(i:u32)->d.Key {
    let odd=(i&1)==1;
    let at=if odd {0.87f64} else {0.25f64};
    let shadow:u32=if odd {0x201050} else {0x002781};
    let accent:u32=if odd {0x884030} else {0xff007e};
    return d.key(f64_from_u32(i),[d.scalar("accentAt",at),d.color("shadow",c.rgb(shadow)),d.color("accent",c.rgb(accent))]);
}
fn fullStrip()->d.Definition {
    let controls=primaryKey(0).controls.concat([d.color("highlight",c.rgb(0xccf8aa))]);
    let keys=c.series(128).map(fn(i)=>primaryKey(i));
    let clip=d.Animation{..d.animation(keys),playback:"pingpong",protect:[d.named("accent")]};
    return d.Definition{..d.definition("primary",controls),steps:Some([48]),animation:Some(clip)};
}
fn visibleStops(program:Result<p.Program,String>,seconds:f64)->List<u32> {
    let frame=at(program,seconds);
    let slots:List<u32>=[0,1,10,12,24,46,47];
    let colors=frame.fold(fn(f)=>f.outputPalette,fn(e)=>[]);
    return slots.map(fn(i)=>c.packed(colors.at_or(i,[])));
}
fn test_full_strip_reuses_the_protected_accent_at_each_seek()->Bool {
    let program=p.ramp(fullStrip());
    let halfway:List<u32>=[0x101c69,0x1b1f6a,0x6a3174,0xff007e,0xe91d7d,0xd2f0a8,0xccf8aa];
    return program.map(fn(q)=>q.duration)==Ok(127f64) && program.map(fn(q)=>length(q.first.outputPalette))==Ok(48) &&
        visibleStops(program,127f64)==[0x201050,0x251251,0x511f5d,0xff007e,0x9c266e,0xdfdca3,0xccf8aa] &&
        visibleStops(program,63.5f64)==halfway && visibleStops(program,127.5f64)==halfway &&
        visibleStops(program,-0.5f64)==halfway;
}
fn test_late_invalid_accent_and_overridden_invalid_base_still_fail_at_prepare()->Bool {
    let spec=fullStrip();
    let badKeys=c.series(128).map(fn(i)=>if i==112 {d.key(112f64,[d.scalar("accentAt",1f64)])} else {primaryKey(i)});
    let invalid=d.Definition{..spec,animation:Some(d.animation(badKeys))};
    let broken=spec.controls.map(fn(v)=>if v.name=="accentAt" {d.scalar("accentAt",0f64)} else {v});
    let tooLong=d.animation(c.series(129).map(fn(i)=>primaryKey(i)));
    let issue="Primary accent position must be between 0 and 1";
    return p.ramp(invalid)==Err(issue) && p.ramp(d.Definition{..spec,controls:broken})==Err(issue) &&
        p.ramp(d.Definition{..spec,animation:Some(tooLong)})==Err("Invalid palette field animation settings");
}
