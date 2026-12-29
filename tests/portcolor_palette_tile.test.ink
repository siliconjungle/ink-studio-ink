module Studio.PaletteTileTests;

import "../src/portcolor_palette_tile.ink" as tile;
import "../src/portcolor_palette_fields.ink" as field;
import "../src/portcolor_palette_ramp.ink" as ramp;
import "../src/portcolor_palette_controls.ink" as d;
import "../src/portcolor_palette_colors.ink" as c;
import "../src/render_effect_projection.ink" as layer;
import "../src/render_effect_surface.ink" as surface;
import "../src/render_effect_registry.ink" as reg;
import "../src/render_stage_masks.ink" as masks;
import "../src/render_mask_raster.ink" as raster;
import "../src/rig.ink" as r;
import "render_projection_fixture.ink" as art;
import "std:json" as j;

record Panel {tile:tile.Tile,program:layer.Program,registry:reg.Registry,}
fn vector(x:String,y:String,z:String)->j.Json {return j.array([j.number(x),j.number(y),j.number(z)]);}
fn setup(name:String,value:Result<tile.Tile,String>,registry:reg.Registry,options:List<j.Member>)->Result<Panel,String> {
    let chart=value?;
    let settings=[art.label("type","projected"),art.label("pattern",name)].concat(options);
    let program=layer.prepare(settings,art.palette(),registry)?;
    return Ok(Panel{tile:chart,program:program,registry:registry});
}
fn wall(name:String,value:Result<tile.Tile,String>,origin:j.Json)->Result<Panel,String> {
    let registry=reg.context(reg.empty().fields,[name])?;
    let plane=j.object([art.member("origin",origin),art.member("across",vector("0","1","0"))]);
    return setup(name,value,registry,[art.member("projection",plane)]);
}
fn input(position:r.Point,time:f64)->layer.Sample {
    let incident=surface.Incident{..art.incident(0f64,time),local:position};
    return layer.Sample{incident:incident,footprint:0f64,base:r.zero()};
}
fn draw(panel:Panel,position:r.Point,time:f64,axes:tile.Axes)->Result<layer.Pixel,String> {
    let chart=tile.capture(panel.tile,time)?;
    let frame=reg.capture(panel.registry,[],time)?;
    let sample=input(position,time);
    let site=layer.request(panel.program,sample,frame)?;
    let event=layer.event(panel.program,sample,site,[])?;
    return layer.resolve(panel.program,event,tile.paint(chart,event,axes));
}
fn read(panel:Result<Panel,String>,x:f64,y:f64,z:f64)->Result<layer.Pixel,String> {
    return panel.fold(fn(q)=>draw(q,r.point(x,y,z),0f64,tile.axes()),fn(e)=>Err(e));
}
fn rgb(pixel:layer.Pixel)->List<f64> {return [pixel.rgb.x,pixel.rgb.y,pixel.rgb.z];}
fn plain(program:Result<field.Program,String>,x:f64,y:f64)->Result<List<f64>,String> {
    let q=program?;
    let color=field.sample(q.first,x,y)?;
    return color.fold(fn(values)=>Ok(values),fn(e)=>Err("Expected an in-bounds swatch"));
}
fn chart(program:Result<field.Program,String>,size:List<f64>,wrap:Bool)->Result<tile.Tile,String> {
    return program.fold(fn(q)=>tile.panel(q,size,wrap),fn(e)=>Err(e));
}
fn palette(panel:Result<Panel,String>,time:f64)->Result<List<List<f64>>,String> {
    let q=panel?;
    let snapshot=tile.capture(q.tile,time)?;
    return Ok(tile.palette(snapshot));
}
fn test_hue_panel_uses_local_coordinates_and_wraps_after_projection()->Bool {
    let colors=d.palette([0,0xffffff,0x777777,0xff0000,0x00ff00,0x0000ff]);
    let spec=d.definition("hueBrightness",[colors,d.pair("hue",0.2f64,0.8f64),d.scalar("saturation",0.45f64)]);
    let program=field.hueBrightness(spec);
    let origin=vector("3","4","1");
    let panel=wall("hue-brightness",chart(program,[2f64,3f64],false),origin);
    let looped=wall("hue-brightness",chart(program,[2f64,3f64],true),origin);
    let first=read(panel,3.5f64,6.25f64,1f64);
    let single=plain(program,0.25f64,0.75f64);
    let clipped=read(panel,5.5f64,6.25f64,1f64);
    let repeated=read(looped,5.5f64,6.25f64,1f64);
    return first.map(fn(p)=>rgb(p))==single && first.map(fn(p)=>p.amount)==Ok(1f64) &&
        clipped.map(fn(p)=>p.amount)==Ok(0f64) && repeated==first && read(looped,1.5f64,3.25f64,1f64)==first;
}
fn test_polar_panel_fits_a_circle_inside_a_wide_tile()->Bool {
    let wheel=d.palette([0,0xffffff,0xff0000,0xffff00,0x00ff00,0x00ffff,0x0000ff,0xff00ff]);
    let program=field.polar(d.Definition{..d.definition("polar",[wheel]),radial:Some("saturation")});
    let panel=wall("polar-colour",chart(program,[4f64,2f64],false),vector("3","4","0"));
    let red=read(panel,6f64,5f64,0f64);
    return read(panel,3.5f64,5f64,0f64).map(fn(p)=>p.amount)==Ok(0f64) &&
        read(panel,5f64,5f64,0f64).map(fn(p)=>p.amount)==Ok(1f64) &&
        red.map(fn(p)=>rgb(p))==Ok([1f64,0f64,0f64]) && red.map(fn(p)=>p.amount)==Ok(1f64) &&
        read(panel,6f64,6f64,0f64).map(fn(p)=>p.amount)==Ok(0f64);
}
fn test_chroma_finish_shares_the_chart_swatches_and_sampling()->Bool {
    let colors=d.palette([0x5c2a22,0xdd9d58,0x36909c,0x9da3aa]);
    let program=field.chromaField(d.definition("complementary",[d.color("color",c.rgb(0xd97a40)),colors]));
    let panel=wall("chroma-field",chart(program,[2f64,4f64],false),vector("1","2","3"));
    let pixel=read(panel,1.5f64,5f64,3f64);
    let colorsAt=palette(panel,0f64);
    return colorsAt==Ok(colors.colors) && colorsAt==program.map(fn(q)=>q.first.outputPalette) &&
        pixel.map(fn(p)=>rgb(p))==plain(program,0.25f64,0.75f64) && pixel.map(fn(p)=>p.amount)==Ok(1f64) &&
        read(panel,0.5f64,5f64,3f64).map(fn(p)=>p.amount)==Ok(0f64);
}
fn ground(program:Result<field.Program,String>)->Result<Panel,String> {
    let registry=reg.context(reg.empty().fields,["palette-coverage"])?;
    return setup("palette-coverage",chart(program,[2f64,2f64],false),registry,[]);
}
fn test_projected_coverage_retains_lead_edges_and_diagnostic_swatches()->Bool {
    let edge=d.Edge{width:0.003f64,color:c.rgb(0xff0000)};
    let stops=d.palette([0,0xffffff]);
    let spec=d.Definition{..d.definition("coverage",[stops]),edge:Some(edge)};
    let panel=ground(field.coverage(spec));
    let redBlue=c.palette([0xff0000,0x0000ff]);
    let diag=d.Definition{..spec,view:Some("boundary"),controls:[stops,d.swatches("ramp",redBlue)]};
    let boundary=ground(field.coverage(diag));
    let red=read(panel,1f64,0f64,1f64);
    return red.map(fn(p)=>rgb(p))==Ok([1f64,0f64,0f64]) &&
        read(panel,0.15f64,0f64,0.15f64).map(fn(p)=>rgb(p))==Ok([0f64,0f64,0f64]) &&
        read(panel,-1f64,0f64,0f64).map(fn(p)=>p.amount)==Ok(0f64) && palette(boundary,0f64)==Ok(redBlue) &&
        read(boundary,1f64,0f64,1f64)==red;
}
fn strip(program:Result<ramp.Program,String>,axis:String)->Result<Panel,String> {
    let item=program.fold(fn(q)=>tile.strip(q,[2f64,2f64],false,axis),fn(e)=>Err(e));
    return wall("palette-ramp",item,vector("0","0","0"));
}
fn test_primary_strip_selects_along_or_across_and_clips_the_other_axis()->Bool {
    let program=ramp.ramp(d.definition("primary",[d.color("accent",c.rgb(0xff0000))]));
    let along=strip(program,"along");
    let across=strip(program,"across");
    let horizontal=read(along,1f64,0f64,0f64);
    return horizontal.map(fn(p)=>rgb(p))==Ok([1f64,0f64,0f64]) &&
        read(across,1f64,0f64,0f64).map(fn(p)=>rgb(p))==Ok([0f64,0f64,0f64]) &&
        read(across,0f64,1f64,0f64)==horizontal && read(along,-1f64,1f64,0f64).map(fn(p)=>p.amount)==Ok(0f64) &&
        read(along,1f64,2.001f64,0f64).map(fn(p)=>p.amount)==Ok(0f64) &&
        strip(program,"depth")==Err("Projected ramp axis must be along or across");
}
fn test_animation_seeks_the_projected_strip_and_its_output_palette_together()->Bool {
    let red=c.rgb(0xff0000);
    let green=c.rgb(0x00ff00);
    let base=d.definition("primary",[d.color("shadow",red),d.color("accent",red),d.color("highlight",red)]);
    let change=[d.color("shadow",green),d.color("accent",green),d.color("highlight",green)];
    let keys=[d.key(0f64,[]),d.key(2f64,change)];
    let track=d.Animation{..d.animation(keys),interpolation:"linear",protect:[d.named("accent")]};
    let program=ramp.ramp(d.Definition{..base,steps:Some([5]),animation:Some(track)});
    let panel=strip(program,"along");
    let point=r.point(0f64,1f64,0f64);
    let middle=panel.fold(fn(q)=>draw(q,point,1f64,tile.axes()),fn(e)=>Err(e));
    let last=panel.fold(fn(q)=>draw(q,point,2f64,tile.axes()),fn(e)=>Err(e));
    let accent=panel.fold(fn(q)=>draw(q,r.point(1f64,1f64,0f64),2f64,tile.axes()),fn(e)=>Err(e));
    let slots=palette(panel,1f64).map(fn(rows)=>rows.map(fn(value)=>c.packed(value)));
    return middle.map(fn(p)=>c.packed(rgb(p)))==Ok(0x808000) && slots.map(fn(ids)=>ids.at_or(0,0))==Ok(0x808000) &&
        last.map(fn(p)=>rgb(p))==Ok(green) && accent.map(fn(p)=>rgb(p))==Ok(red) &&
        read(panel,0f64,1f64,0f64).map(fn(p)=>rgb(p))==Ok(red) &&
        panel.fold(fn(q)=>draw(q,point,1f64,tile.axes()),fn(e)=>Err(e))==middle;
}
fn sceneColors()->d.Control {
    return d.palette([0xffffff,0x808080,0,0xff0000,0x0000ff,0x800000,0x000080]);
}
fn painted(panel:Result<Panel,String>,x:f64,reverse:Bool)->Result<List<f64>,String> {
    let z=j.number("0");
    let w=j.number("255");
    let data=j.array([j.array([z,z,z,w,w,w])]);
    let texture=j.object([art.number("width","2"),art.number("height","1"),art.number("channels","3"),art.member("frames",data)]);
    let settings=[art.member("raster",texture),art.label("channel","red"),art.member("scale",art.pair("2","2"))];
    let source=raster.texture(settings,masks.xz())?;
    let point=r.point(x,0f64,1f64);
    let value=masks.sample(source,point,0f64).ok_or("Missing red channel")?;
    let hsv=if reverse {field.Axes{..field.axes(),brightness:Some(1f64-value)}}
        else {field.Axes{..field.axes(),hue:Some(2f64/3f64+value/3f64)}};
    let q=panel?;
    let pixel=draw(q,point,0f64,tile.Axes{..tile.axes(),hsv:hsv})?;
    return Ok(rgb(pixel));
}
fn test_projected_texel_drives_hue_or_reverses_brightness()->Bool {
    let high=field.hueBrightness(d.definition("hueBrightness",[sceneColors(),d.pair("brightness",1f64,1f64)]));
    let normal=field.hueBrightness(d.definition("hueBrightness",[sceneColors()]));
    let name="hue-brightness";
    let registry=reg.context(reg.empty().fields,[name]).fold(fn(v)=>v,fn(e)=>reg.empty());
    let a=setup(name,chart(high,[2f64,2f64],false),registry,[]);
    let b=setup(name,chart(normal,[2f64,2f64],false),registry,[]);
    return painted(a,0.25f64,false)==Ok([0f64,0f64,1f64]) && painted(a,1.25f64,false)==Ok([1f64,0f64,0f64]) &&
        painted(b,1.25f64,true)==Ok([0f64,0f64,0f64]);
}
record Driven {requests:u32,rgb:List<f64>,}
fn paintChannel(program:Result<field.Program,String>)->Result<Panel,String> {
    let shader="chroma-field";
    let initial=reg.context(reg.empty().fields,[shader])?;
    let source=reg.Input{name:"paint",channels:["crease"],volume:false,revision:1,data:j.null()};
    let registry=reg.supplied(initial,source)?;
    return setup(shader,chart(program,[2f64,2f64],false),registry,[art.label("field","paint")]);
}
fn channel(program:Result<field.Program,String>,amount:f64)->Result<Driven,String> {
    let panel=paintChannel(program)?;
    let chart=tile.capture(panel.tile,0f64)?;
    let frame=reg.capture(panel.registry,["paint"],0f64)?;
    let sample=input(r.point(0.5f64,0f64,0.5f64),0f64);
    let site=layer.request(panel.program,sample,frame)?;
    let event=layer.event(panel.program,sample,site,[Ok(amount)])?;
    let signal=reg.at(event.field,"crease");
    let axes=tile.Axes{..tile.axes(),u:Some(signal),v:Some(signal)};
    let pixel=layer.resolve(panel.program,event,tile.paint(chart,event,axes))?;
    return Ok(Driven{requests:length(site.field.requests),rgb:rgb(pixel)});
}
fn test_one_captured_channel_drives_both_chroma_coordinates()->Bool {
    let spec=d.definition("desaturation",[d.color("color",c.rgb(0x51b28e)),d.scalar("neutralLightness",0.89f64),
        d.pair("shade",1f64,0f64),d.color("shadow",c.rgb(0x101a21))]);
    let program=field.chromaField(spec);
    let a=channel(program,0.61f64);
    let b=channel(program,0.2f64);
    return a.map(fn(hit)=>hit.requests)==Ok(1) && a.map(fn(hit)=>hit.rgb)==plain(program,0.61f64,0.61f64) &&
        b.map(fn(hit)=>hit.rgb)==plain(program,0.2f64,0.2f64) && a!=b;
}
fn test_bound_axes_preserve_disk_clipping_and_reject_illegal_dimensions()->Bool {
    let program=field.polar(d.definition("polar",[d.palette([0xff0000,0x0000ff])]));
    let name="polar-colour";
    let registry=reg.context(reg.empty().fields,[name]).fold(fn(v)=>v,fn(e)=>reg.empty());
    let panel=setup(name,chart(program,[2f64,2f64],false),registry,[]);
    let settings=field.Axes{hue:Some(0f64),brightness:Some(1f64),saturation:Some(1f64)};
    let axes=tile.Axes{..tile.axes(),hsv:settings};
    let center=r.point(1f64,0f64,1f64);
    let hit=panel.fold(fn(q)=>draw(q,center,0f64,axes),fn(e)=>Err(e));
    let corner=panel.fold(fn(q)=>draw(q,r.zero(),0f64,axes),fn(e)=>Err(e));
    let custom=tile.Axes{..axes,u:Some(0.5f64),v:Some(0.5f64)};
    let outside=panel.fold(fn(q)=>draw(q,r.point(3f64,0f64,0f64),0f64,custom),fn(e)=>Err(e));
    let bad=tile.Axes{..axes,hsv:field.Axes{..settings,brightness:Some(2f64)}};
    let invalid=panel.fold(fn(q)=>draw(q,center,0f64,bad),fn(e)=>Err(e));
    let rampPanel=strip(ramp.ramp(d.definition("primary",[d.color("accent",c.rgb(0x0000ff))])),"along");
    let unsupported=rampPanel.fold(fn(q)=>draw(q,center,0f64,axes),fn(e)=>Err(e));
    let empty="A projected palette tile needs two positive finite dimensions";
    return hit.map(fn(p)=>rgb(p))==Ok([1f64,0f64,0f64]) && hit.map(fn(p)=>p.amount)==Ok(1f64) &&
        corner.map(fn(p)=>p.amount)==Ok(0f64) && outside.map(fn(p)=>p.amount)==Ok(0f64) &&
        invalid==Err("Invalid axes for this palette tile") && unsupported==invalid &&
        chart(program,[0f64,1f64],false)==Err(empty) && chart(program,[1f64],false)==Err(empty) &&
        chart(program,[1e300f64,1e-30f64],false)==Err("A projected polar aspect ratio must be finite");
}
fn stale(panel:Result<Panel,String>)->Result<layer.Pixel,String> {
    let p=panel?;
    let first=tile.capture(p.tile,0f64)?;
    let next=reg.capture(p.registry,[],1f64)?;
    let sample=input(r.point(0f64,1f64,0f64),1f64);
    let site=layer.request(p.program,sample,next)?;
    let event=layer.event(p.program,sample,site,[])?;
    return tile.paint(first,event,tile.axes());
}
fn test_retained_palette_frame_rejects_a_stale_projection_event()->Bool {
    let colors=d.palette([0,0xff0000]);
    let atEnd=d.palette([0,0x00ff00]);
    let keys=[d.key(0f64,[]),d.key(1f64,[atEnd])];
    let spec=d.definition("hueBrightness",[colors]);
    let program=field.hueBrightness(d.Definition{..spec,animation:Some(d.animation(keys))});
    let panel=wall("hue-brightness",chart(program,[1f64,1f64],false),vector("0","0","0"));
    let fresh=panel.fold(fn(p)=>draw(p,r.point(0f64,1f64,0f64),1f64,tile.axes()),fn(e)=>Err(e));
    return stale(panel)==Err("Palette tile and projected sample must have the same time") &&
        fresh.map(fn(p)=>rgb(p))==Ok([0f64,1f64,0f64]) && palette(panel,1f64)==Ok(atEnd.colors) &&
        read(panel,0f64,1f64,0f64).map(fn(p)=>rgb(p))==Ok([1f64,0f64,0f64]);
}
