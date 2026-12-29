module Studio.PaletteFieldTests;
import "../src/portcolor_palette_fields.ink" as p;
import "../src/portcolor_palette_controls.ink" as d;
import "../src/portcolor_palette_colors.ink" as c;
import "../src/portcolor_palette_plane.ink" as plane;
import "../src/js_math.ink" as math;

fn near(a:f64,b:f64)->Bool {return math.abs(a-b)<1e-7f64;}
fn pick(program:Result<p.Program,String>,u:f64,v:f64)->i32 {
    let result=program.fold(fn(x)=>p.index(x.first,u,v),fn(e)=>Err(e));
    return result.fold(fn(i)=>i,fn(e)=> -2);
}
fn sample(program:Result<p.Program,String>,u:f64,v:f64)->Result<Option<List<f64>>,String> {
    return program.fold(fn(x)=>p.sample(x.first,u,v),fn(e)=>Err(e));
}
fn raster(program:Result<p.Program,String>,w:u32,h:u32,t:f64)->Result<p.Raster,String> {
    return program.fold(fn(x)=>p.raster(x,w,h,t),fn(e)=>Err(e));
}
fn ids(image:Result<p.Raster,String>)->List<i32> {
    return image.fold(fn(x)=>x.indices.fold(fn(v)=>v,fn(n)=>[]),fn(e)=>[]);
}
fn alpha(image:Result<p.Raster,String>)->List<u32> {
    return image.fold(fn(x)=>x.alpha.fold(fn(v)=>v,fn(n)=>[]),fn(e)=>[]);
}
fn colors()->d.Control {return d.palette([0,0xffffff,0x777777,0xff0000,0x00ff00,0x0000ff]);}
fn wheel()->d.Control {return d.palette([0,0xffffff,0xff0000,0xffff00,0x00ff00,0x00ffff,0x0000ff,0xff00ff]);}
fn test_hue_brightness_wrap_clamp_and_neutral_rows()->Bool {
    let field=p.hueBrightness(d.definition("hueBrightness",[colors()]));
    let hues=[0f64,1f64/3f64,2f64/3f64,1f64];
    let choices=hues.map(fn(h)=>pick(field,h,1f64));
    let seam=p.hueBrightness(d.definition("hueBrightness",[colors(),d.pair("hue",0.8f64,1.2f64)]));
    let neutral=p.hueBrightness(d.definition("hueBrightness",[colors(),d.scalar("saturation",0f64)]));
    let image=ids(raster(neutral,16,8,0f64));
    let rows=c.series(128).map(fn(i)=>image.at_or(i,-1)==image.at_or(quot_or(i,16,0)*16,-2));
    let black:i32=0;
    let dark=p.hueBrightness(d.definition("hueBrightness",[colors(),d.scalar("saturation",0f64),d.pair("brightness",0.1f64,0.2f64)]));
    return choices==[3,4,5,3] && sample(field,0.45f64,0f64)==Ok(Some([0f64,0f64,0f64])) &&
        pick(seam,0.5f64,1f64)==3 && image.at_or(0,-1)==1 && image.at_or(127,-1)==0 &&
        length(rows.filter(fn(ok)=>ok))==128 && ids(raster(dark,4,4,0f64))==buffer_fill(16,black).freeze();
}
fn test_polar_brightness_saturation_and_rotation()->Bool {
    let config=d.definition("polar",[wheel()]);
    let value=p.polar(config);
    let rotated=p.polar(d.definition("polar",[wheel(),d.scalar("rotation",0.5f64)]));
    let inverse=p.polar(d.definition("polar",[wheel(),d.pair("range",1f64,0f64),d.scalar("saturation",0f64)]));
    let sat=p.polar(d.Definition{..config,radial:Some("saturation")});
    return pick(value,0.5f64,0.5f64)==0 && pick(value,1f64,0.5f64)==2 && pick(value,0f64,0.5f64)==5 &&
        pick(value,0.75f64,0.5f64-sqrt(3f64)/4f64)==7 && pick(rotated,1f64,0.5f64)==5 &&
        pick(inverse,0.5f64,0.5f64)==1 && pick(inverse,1f64,0.5f64)==0 &&
        pick(sat,0.5f64,0.5f64)==1 && pick(sat,1f64,0.5f64)==2 && pick(sat,0f64,0.5f64)==5;
}
fn test_wide_disk_black_and_transparency()->Bool {
    let field=p.polar(d.definition("polar",[wheel()]));
    let wide=raster(field,17,9,0f64);
    let square=raster(field,9,9,0f64);
    let a=ids(wide);
    let b=alpha(wide);
    let from=c.series(81).map(fn(i)=>quot_or(i,9,0)*17+4+rem_or(i,9,0));
    return sample(field,0f64,0f64)==Ok(None) &&
        from.map(fn(i)=>a.at_or(i,-2))==ids(square) && from.map(fn(i)=>b.at_or(i,2))==alpha(square) &&
        a.at_or(68,-2)== -1 && b.at_or(68,2)==0 && a.at_or(76,-1)==0 && b.at_or(76,2)==255 &&
        a.at_or(8,-1)==4 && a.at_or(80,-1)==2 && b.at_or(4,2)==0;
}
fn test_hsv_guards_and_axis_override()->Bool {
    let field=p.hueBrightness(d.definition("hueBrightness",[colors()]));
    let axes=p.Axes{..p.axes(),hue:Some(1f64/3f64),brightness:Some(1f64)};
    let green=field.fold(fn(v)=>p.sampleAxes(v.first,0f64,0f64,axes),fn(e)=>Err(e));
    let invalid=p.polar(d.Definition{..d.definition("polar",[wheel(),d.scalar("saturation",0.5f64)]),radial:Some("saturation")});
    let nan=f64_from_bits(0x7ff8000000000000);
    return green==Ok(Some([0f64,1f64,0f64])) && sample(field,nan,1f64)==Err("Palette field coordinates must be finite") &&
        invalid==Err("Set only the fixed axis in [0, 1]. Use range to control the radial axis") &&
        p.polar(d.definition("polar",[wheel(),d.pair("range", -0.1f64,1f64)])).fold(fn(v)=>false,fn(e)=>true) &&
        p.hueBrightness(d.definition("hueBrightness",[colors(),d.scalar("saturation",1.1f64)])).fold(fn(v)=>false,fn(e)=>true) &&
        p.hueBrightness(d.definition("hueBrightness",[d.swatches("palette",[[]])])).fold(fn(v)=>false,fn(e)=>true) &&
        raster(field,1024,1025,0f64)==Err("Palette field raster needs positive integer dimensions and at most 1,048,576 pixels");
}
fn measurement(program:Result<p.Program,String>,x:f64,y:f64)->plane.Measurement {
    let value=program.fold(fn(q)=>p.measure(q.first,x,y),fn(e)=>Err(e));
    return value.fold(fn(row)=>row,fn(e)=>plane.Measurement{index:99,error: -1f64,boundary: -1f64});
}
fn gray()->d.Definition {return d.definition("coverage",[d.palette([0,0xffffff])]);}
fn test_coverage_weighted_bisector_and_parallel_competitors()->Bool {
    let field=p.coverage(gray());
    let row=measurement(field,0.3f64,0.2f64);
    let parallel=p.coverage(d.definition("coverage",[d.palette([0,0x0000ff,0])]));
    let slice=d.Slice{origin:[0f64,0f64,0f64],along:[1f64,0f64,0f64],across:[2f64,0f64,0f64]};
    let invalid=p.coverage(d.Definition{..gray(),slice:Some(slice)});
    return row.index==0 && near(row.error,sqrt(0.3f64*0.09f64+0.55f64*0.04f64+0.15f64*0.25f64)) &&
        near(row.boundary,(0.3f64*0.4f64+0.55f64*0.6f64)/(2f64*sqrt(0.85f64))) &&
        pick(field,0.5f64,0.5f64)==0 && near(measurement(field,0.5f64,0.5f64).boundary,0f64) &&
        pick(field,0.9f64,0.9f64)==1 && measurement(parallel,0.3f64,0.4f64).boundary==math.infinity() &&
        pick(parallel,0.3f64,0.4f64)==0 && invalid==Err("Coverage slice axes must span a plane");
}
fn test_boundary_considers_every_competitor()->Bool {
    let def=d.definition("coverage",[d.palette([0,0x000080,0xff0000])]);
    let slice=d.Slice{origin:[0f64,0f64,0.245f64],along:[1f64,0f64,0f64],across:[0f64,1f64,0f64]};
    let field=p.coverage(d.Definition{..def,slice:Some(slice)});
    let row=measurement(field,0.49f64,0.03f64);
    return near(row.boundary,0.01f64*sqrt(0.3f64)) && row.index==0;
}
fn test_oklab_slice_keeps_metrics_under_diagnostic_recoloring()->Bool {
    let colors=d.palette([0xff0000,0x001147]);
    let red=c.lab(c.rgb(0xff0000));
    let slice=d.Slice{origin:red,along:[0f64,0.4f64,0f64],across:[0f64,0f64,0.4f64]};
    let config=d.Definition{..d.definition("coverage",[colors]),space:Some("oklab"),slice:Some(slice)};
    let field=p.coverage(config);
    let error=p.coverage(d.Definition{..config,controls:[colors,d.swatches("ramp",c.palette([0,0xffffff]))],view:Some("error")});
    let nearest=raster(field,7,7,0f64);
    let report=raster(error,7,7,0f64);
    return ids(nearest)==ids(report) && length(ids(report))==49 && pick(field,0f64,0f64)==0 &&
        near(measurement(field,0f64,0f64).error,0f64) &&
        nearest.map(fn(v)=>v.errors)==report.map(fn(v)=>v.errors) &&
        nearest.map(fn(v)=>v.boundaries)==report.map(fn(v)=>v.boundaries) &&
        nearest.map(fn(v)=>v.rgb)!=report.map(fn(v)=>v.rgb);
}
fn test_edge_slot_and_diagnostic_output_are_distinct_from_site_index()->Bool {
    let edge=d.Edge{width:0.003f64,color:c.rgb(0xff0000)};
    let def=d.Definition{..gray(),edge:Some(edge)};
    let nearest=p.coverage(def);
    let ramp=d.swatches("ramp",c.palette([0xff0000,0x0000ff]));
    let boundary=p.coverage(d.Definition{..def,view:Some("boundary"),controls:gray().controls.concat([ramp])});
    let tooMany=p.coverage(d.Definition{..def,controls:[d.palette(c.series(48))]});
    let black=p.coverage(d.Definition{..def,edge:Some(d.Edge{..edge,color:c.rgb(0)})});
    return sample(nearest,0.5f64,0.5f64)==Ok(Some([1f64,0f64,0f64])) &&
        pick(nearest,0.5f64,0.5f64)==0 && sample(nearest,0.075f64,0.075f64)==Ok(Some(c.rgb(0))) &&
        boundary.map(fn(q)=>q.first.outputPalette)==Ok(c.palette([0xff0000,0x0000ff])) &&
        sample(boundary,0.5f64,0.5f64)==Ok(Some(c.rgb(0xff0000))) &&
        sample(boundary,0f64,0f64)==Ok(Some(c.rgb(0x0000ff))) &&
        black.map(fn(q)=>length(q.first.outputPalette))==Ok(2) &&
        tooMany==Err("Coverage edge and swatches must fit in 48 output colors");
}
fn test_coverage_rejects_illegal_slices_ramps_and_widths()->Bool {
    let bad=d.Definition{..gray(),view:Some("boundary"),controls:gray().controls.concat([d.color("ramp",c.rgb(0))])};
    let badSlice=d.Slice{origin:[0f64,11f64,0f64],along:[1f64,0f64,0f64],across:[0f64,1f64,0f64]};
    return p.coverage(bad)==Err("A diagnostic ramp needs at least two colors") &&
        p.coverage(d.Definition{..gray(),slice:Some(badSlice)})==Err("Coverage slice needs bounded XYZ vectors for origin, along and across") &&
        p.coverage(d.Definition{..gray(),edge:Some(d.Edge{width:0f64,color:c.rgb(0)})})==Err("Coverage edge requires a positive width and a color") &&
        p.coverage(d.Definition{..gray(),controls:gray().controls.concat([d.pair("displayRange",1f64,1f64)])})==Err("Coverage display range must be finite, nonnegative and increasing");
}
fn rgb(f:Result<p.Program,String>,u:f64,v:f64)->List<f64> {
    return sample(f,u,v).fold(fn(row)=>row.fold(fn(value)=>value,fn(n)=>[]),fn(e)=>[]);
}
fn component(lab:List<f64>,i:u32)->f64 {return lab.at_or(i,0f64);}
fn achromatic(value:List<f64>)->Bool {
    return length(value)==3 && near(component(value,0),component(value,1)) && near(component(value,1),component(value,2));
}
fn magnitude(lab:List<f64>)->f64 {return math.hypot(component(lab,1),component(lab,2));}
fn orange()->d.Control {return d.color("color",c.rgb(0xd97a40));}
fn test_chroma_opposite_explicit_neutral_and_shadow_endpoints()->Bool {
    let field=p.chromaField(d.definition("complementary",[orange(),d.scalar("neutralLightness",0.64f64)]));
    let start=rgb(field,0f64,1f64);
    let a=c.lab(start);
    let b=c.lab(rgb(field,1f64,1f64));
    let product=component(a,1)*component(b,1)+component(a,2)*component(b,2);
    let middle=rgb(field,0.5f64,1f64);
    let shadow=p.chromaField(d.definition("complementary",[orange(),d.pair("shade",1f64,0f64),d.color("shadow",c.rgb(0x132b50))]));
    return start==[217f64/255f64,122f64/255f64,64f64/255f64] && near(component(a,0),component(b,0)) &&
        near(product/(magnitude(a)*magnitude(b)), -1f64) && achromatic(middle) &&
        near(component(c.lab(middle),0),0.64f64) && rgb(shadow,0.3f64,-1f64)==c.rgb(0x132b50) &&
        rgb(shadow,0.9f64,0f64)==rgb(shadow,0.3f64,0f64);
}
fn test_directed_hue_arcs_and_incompatible_neutral()->Bool {
    let def=d.definition("complementary",[orange(),d.color("opposite",c.rgb(0x3f97ad))]);
    let a=p.chromaField(d.Definition{..def,route:Some("increasing")});
    let b=p.chromaField(d.Definition{..def,route:Some("decreasing")});
    let invalid=p.chromaField(d.Definition{..def,route:Some("increasing"),controls:def.controls.concat([d.scalar("neutralLightness",0.3f64)])});
    let left=rgb(a,0.5f64,1f64);
    let right=rgb(b,0.5f64,1f64);
    return left!=right && near(component(left,0),0.453169705190044f64) && near(component(right,0),0.662175243747931f64) &&
        magnitude(c.lab(left))>0.06f64 && magnitude(c.lab(right))>0.06f64 &&
        rgb(a,0f64,1f64)==c.rgb(0xd97a40) && rgb(b,0f64,1f64)==rgb(a,0f64,1f64) &&
        rgb(a,1f64,1f64)==c.rgb(0x3f97ad) && rgb(b,1f64,1f64)==rgb(a,1f64,1f64) &&
        invalid==Err("Use a neutral or directed hue route, with shade and neutral lightness in [0, 1]");
}
fn test_desaturation_bands_emit_palette_bytes_and_indices()->Bool {
    let source=d.color("color",c.rgb(0x21ab83));
    let field=p.chromaField(d.definition("desaturation",[source]));
    let pale=rgb(field,1f64,1f64);
    let colors=d.palette([0x19233c,0x35af86,0xffffff]);
    let controls=[source,colors,d.scalar("neutralLightness",0.94f64),d.pair("shade",1f64,0f64)];
    let def=d.Definition{..d.definition("desaturation",controls),steps:Some([5,3])};
    let limited=p.chromaField(def);
    let image=raster(limited,10,6,0f64);
    let indices=ids(image);
    let first:List<i32>=[1,1,1,1,1,1,2,2,2,2];
    let zero:i32=0;
    let bad=d.Definition{..def,steps:Some([1,4])};
    let bytes=image.map(fn(v)=>v.rgb).fold(fn(v)=>v,fn(e)=>[]);
    let chosen=indices.map(fn(i)=>colors.colors.at_or(c.index(f64_from_i32(i)),[]));
    let expected=d.flatten(chosen).map(fn(v)=>c.index(floor(v*255f64+0.5f64)));
    return p.chromaField(bad)==Err("Chroma field steps need two integers from 2 to 48") &&
        achromatic(pale) && near(component(c.lab(pale),0),component(c.lab(c.rgb(0x21ab83)),0)) &&
        indices==first.concat(first).concat(buffer_fill(40,zero).freeze()) && bytes==expected &&
        pick(limited,0.95f64,0.91f64)==2 && pick(limited,0.45f64,0.4f64)==0 &&
        p.chromaField(d.definition("desaturation",[source,d.color("opposite",c.rgb(0))])).fold(fn(v)=>false,fn(e)=>true);
}
fn resolve(name:String)->List<f64> {
    if name=="spark" {return [1f64,0.8f64,0.3f64];}
    return c.parse(name).fold(fn(v)=>v,fn(e)=>[]);
}
fn test_animated_slots_preserve_named_and_indexed_colors()->Bool {
    let names=d.resolve("palette",["#000000","#00ffff","spark","#222888"],fn(s)=>resolve(s));
    let base=d.definition("hueBrightness",[names,d.scalar("saturation",0.8f64)]);
    let update=d.palette([0x180021,0x9100ff,0xffffff,0x00ff00]);
    let keys=[d.key(0f64,[]),d.key(2f64,[update])];
    let animation=d.Animation{..d.animation(keys),interpolation:"linear",protect:[d.named("spark"),d.index(0)]};
    let field=p.hueBrightness(d.Definition{..base,animation:Some(animation)});
    let first=raster(field,24,24,0f64);
    let half=raster(field,24,24,1f64);
    let last=raster(field,24,24,2f64);
    let middle=half.fold(fn(v)=>v.palette.fold(fn(q)=>q,fn(n)=>[]),fn(e)=>[]);
    return ids(first)==ids(half) && ids(first)==ids(last) && length(ids(last))==576 &&
        first.map(fn(v)=>v.rgb)!=last.map(fn(v)=>v.rgb) &&
        middle.at_or(0,[])==c.rgb(0) && middle.at_or(2,[])==[1f64,0.8f64,0.3f64] &&
        middle.at_or(1,[])==[145f64/510f64,0.5f64,1f64];
}
fn test_animation_slot_count_unknown_key_lock_and_temporal_guards()->Bool {
    let base=d.definition("hueBrightness",[colors()]);
    let first=d.key(0f64,[]);
    let wrong=d.animation([first,d.key(2f64,[d.palette([0])])]);
    let unknown=d.animation([first,d.key(2f64,[d.scalar("saturation",0f64)])]);
    let invalid=d.Animation{..d.animation([first,d.key(2f64,[])]),protect:[d.index(9)]};
    let anim=d.animation([first,first]);
    return p.hueBrightness(d.Definition{..base,animation:Some(wrong)})==Err("Animated palette lists must keep their slot count") &&
        p.hueBrightness(d.Definition{..base,animation:Some(invalid)})==Err("Unknown protected palette slot or stop") &&
        p.hueBrightness(d.Definition{..base,animation:Some(unknown)})==Err("Palette field keys must animate controls supplied in the base definition") &&
        p.hueBrightness(d.Definition{..base,animation:Some(anim)})==Err("Palette field animation keys must increase from time zero");
}
fn test_animated_coverage_edge_and_chroma_keep_original_matching_slots()->Bool {
    let swap=d.animation([d.key(0f64,[]),d.key(1f64,[d.palette([0xffffff,0])])]);
    let edge=d.Edge{width:0.01f64,color:c.rgb(0)};
    let nearest=p.coverage(d.Definition{..gray(),edge:Some(edge),animation:Some(swap)});
    let first=raster(nearest,5,3,0f64);
    let last=raster(nearest,5,3,1f64);
    let colored=nearest.fold(fn(program)=>p.frame(program,1f64),fn(e)=>Err(e));
    let base=d.definition("desaturation",[d.color("color",c.rgb(0xffffff)),d.palette([0,0xffffff])]);
    let chroma=p.chromaField(d.Definition{..base,animation:Some(swap)});
    let before=raster(chroma,5,3,0f64);
    let after=raster(chroma,5,3,1f64);
    return ids(first)==ids(last) && length(ids(last))==15 &&
        first.map(fn(v)=>v.rgb)!=last.map(fn(v)=>v.rgb) &&
        colored.map(fn(f)=>f.outputPalette)==Ok(c.palette([0xffffff,0,0])) &&
        colored.fold(fn(f)=>p.sample(f,0.5f64,0.5f64),fn(e)=>Err(e))==Ok(Some(c.rgb(0))) &&
        ids(before)==ids(after) && length(ids(after))==15 && before.map(fn(v)=>v.rgb)!=after.map(fn(v)=>v.rgb);
}
fn test_polar_rotation_turn_loop_and_invalid_key()->Bool {
    let base=d.definition("polar",[wheel(),d.scalar("rotation",0f64)]);
    let keys=[d.key(0f64,[]),d.key(2f64,[d.scalar("rotation",1f64)])];
    let loop=d.Animation{..d.animation(keys),playback:"loop",interpolation:"linear"};
    let disk=p.polar(d.Definition{..base,animation:Some(loop)});
    let half=disk.fold(fn(v)=>p.frame(v,-1f64),fn(e)=>Err(e));
    let bad=d.Animation{..loop,keys:[d.key(0f64,[]),d.key(2f64,[d.scalar("rotation",0.2f64)])]};
    let invalid=p.polar(d.Definition{..base,animation:Some(bad)});
    return half.fold(fn(f)=>p.index(f,1f64,0.5f64),fn(e)=>Err(e))==Ok(5) &&
        raster(disk,5,5,0f64)==raster(disk,5,5,2f64) && invalid==Err("Palette field loop endpoints must match or differ by whole hue turns");
}
fn test_polar_loop_compares_whole_turn_delta_at_large_offsets()->Bool {
    let base=d.definition("polar",[wheel(),d.scalar("rotation",100000000000000.2f64)]);
    let first=d.key(0f64,[]);
    let keys=[first,d.key(1f64,[d.scalar("rotation",0.2f64)])];
    let loop=d.Animation{..d.animation(keys),playback:"loop"};
    let invalid=d.Animation{..loop,keys:[first,d.key(1f64,[d.scalar("rotation",0.25f64)])]};
    let disk=p.polar(d.Definition{..base,animation:Some(loop)});
    return disk.map(fn(v)=>v.duration)==Ok(1f64) && pick(disk,1f64,0.5f64)==3 &&
        raster(disk,5,5,0f64)==raster(disk,5,5,1f64) &&
        p.polar(d.Definition{..base,animation:Some(invalid)})==Err("Palette field loop endpoints must match or differ by whole hue turns");
}
fn test_nearest_ignores_unused_diagnostic_ramp()->Bool {
    let empty=d.definition("coverage",[d.palette([0,0xffffff]),d.swatches("ramp",[])]);
    let bad=d.swatches("ramp",[[f64_from_bits(0x7ff8000000000000),0f64,0f64]]);
    let unused=d.definition("coverage",[d.palette([0,0xffffff]),bad]);
    let keys=[d.key(0f64,[]),d.key(1f64,[])];
    let loop=d.Animation{..d.animation(keys),playback:"loop"};
    let field=p.coverage(d.Definition{..unused,view:Some("nearest"),animation:Some(loop)});
    return pick(p.coverage(empty),0.9f64,0.9f64)==1 &&
        field.map(fn(v)=>v.first.outputPalette)==Ok(c.palette([0,0xffffff])) &&
        raster(field,3,4,0.5f64)==raster(p.coverage(gray()),3,4,0f64) &&
        p.coverage(d.Definition{..empty,view:Some("error")})==Err("Invalid palette field swatch or control") &&
        p.coverage(d.Definition{..unused,view:Some("boundary")})==Err("Invalid palette field swatch or control");
}
fn test_nearest_validates_every_key_when_ramp_changes()->Bool {
    let invalid=d.hex("ramp",["nonsense"]);
    let base=d.definition("coverage",[d.palette([0,0xffffff]),invalid]);
    let start=d.key(0f64,[d.color("ramp",c.rgb(0x888888))]);
    let last=d.key(1f64,[d.color("ramp",c.rgb(0x444444))]);
    let fallback=d.animation([d.key(0f64,[]),last]);
    let mismatch=d.animation([start,d.key(1f64,[d.swatches("ramp",c.palette([0,0x444444]))])]);
    let bad=d.animation([start,d.key(1f64,[invalid])]);
    let replaced=p.coverage(d.Definition{..base,animation:Some(d.animation([start,last]))});
    return replaced.map(fn(v)=>v.duration)==Ok(1f64) &&
        raster(replaced,4,3,0.5f64)==raster(p.coverage(gray()),4,3,0f64) &&
        p.coverage(d.Definition{..base,animation:Some(fallback)})==Err("Invalid animated palette control") &&
        p.coverage(d.Definition{..base,animation:Some(bad)})==Err("Invalid animated palette list") &&
        p.coverage(d.Definition{..base,animation:Some(mismatch)})==Err("Animated palette lists must keep their slot count");
}
