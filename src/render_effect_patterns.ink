module Studio.RenderEffectPatterns;

import "std:json" as j;
import "rig.ink" as r;
import "geometry_math.ink" as math;
import "pixel_values.ink" as v;
import "surface_look.ink" as look;
import "splats_effects.ink" as fx;
import "splats_motifs.ink" as motifs;
import "render_effect_ramp.ink" as ramp;
import "render_effect_registry.ink" as reg;
import "render_effect_indexed.ink" as indexed;
import "render_mask_raster.ink" as art;
import "render_stage_masks.ink" as mask;

// field-bands.js binds a hard edge inside the first occupied band.
// Keep the optional edge pigment last in the output palette.
record Stop {at:f64,rgb:r.Point,}
record Bands {stops:List<Stop>,rim:Option<Stop>,}
enum Mode {Plain,Motif(String),Stepped(Bands),Rgba(mask.Texture),Slots(indexed.Raster),Shader(String),}
record Pattern {mode:Mode,palette:List<r.Point>,}
record Paint {rgb:r.Point,amount:f64,}
fn stop(m:List<j.Member>,key:String,p:look.Palette)->Result<Stop,String> {
    let t=v.number(v.get(m,key));
    if !v.only(m,[key,"color"]) || !v.has(m,"color") || !is_finite(t) || t<0f64 || t>1f64 {
        return Err("Field bands require a color and a threshold in [0,1]");
    }
    let c=ramp.pigment(p,v.get(m,"color"))?;
    return Ok(Stop{at:t,rgb:c});
}
fn stops(raw:j.Json,p:look.Palette)->Result<List<Stop>,String> {
    let rows=v.items(raw);
    if length(rows)==0 || length(rows)>32 {return Err("Expected 1 to 32 color stops");}
    var last:f64= -1f64;
    var out:Buffer<Stop>=Buffer.empty();
    var valid:Bool=true;
    for q in rows {
        let result=stop(v.fields(q),"at",p);
        let entry=result.fold(fn(q)=>q,fn(reason)=>Stop{at: -1f64,rgb:r.zero()});
        valid=valid && entry.at>last;
        last=entry.at;
        out=out.push(entry);
    }
    if !valid {return Err("Field band stops need strictly increasing thresholds and colors");}
    return Ok(out.freeze());
}
fn bands(raw:j.Json,p:look.Palette)->Result<Pattern,String> {
    let m=v.fields(raw);
    if !v.only(m,["stops","edge"]) {return Err("Unknown field bands setting");}
    let entries=stops(v.get(m,"stops"),p)?;
    let colors=entries.map(fn(s)=>s.rgb);
    let plain=Bands{stops:entries,rim:None};
    if !v.has(m,"edge") {return Ok(Pattern{mode:Mode.Stepped(plain),palette:colors});}
    let edge=stop(v.fields(v.get(m,"edge")),"width",p)?;
    let fallback=Stop{at:1f64,rgb:r.zero()};
    let start=entries.at_or(0,fallback).at;
    if edge.at<=0f64 || edge.at>entries.at_or(1,fallback).at-start+2.220446049250313e-16f64 {
        return Err("The edge width must fit inside the first field band");
    }
    let rim=Stop{at:start+edge.at,rgb:edge.rgb};
    return Ok(Pattern{mode:Mode.Stepped(Bands{..plain,rim:Some(rim)}),palette:colors.concat([edge.rgb])});
}
fn basic(mode:Mode)->Pattern {return Pattern{mode:mode,palette:[]};}
fn identify(name:String,m:List<j.Member>,p:look.Palette,c:reg.Registry)->Result<Pattern,String> {
    if name=="bands" {return bands(v.get(m,"bands"),p);}
    if name=="indexed" {
        let raw=indexed.prepare(v.get(m,"raster"),v.get(m,"cycles"),p)?;
        return Ok(Pattern{mode:Mode.Slots(raw),palette:raw.palette});
    }
    if name=="raster" {
        let t=art.colorFrames(v.get(m,"raster"))?;
        return Ok(basic(Mode.Rgba(t)));
    }
    if reg.registered(c,name) {return Ok(basic(Mode.Shader(name)));}
    if name=="solid" {return Ok(basic(Mode.Plain));}
    if name=="contour" || name=="stripes" || name=="hatch" || name=="chevrons" ||
        name=="rings" || name=="dots" || name=="checker" {return Ok(basic(Mode.Motif(name)));}
    return Err("Unknown projected pattern");
}
pub fn prepare(name:String,m:List<j.Member>,p:look.Palette,c:reg.Registry)->Result<Pattern,String> {
    let layer=identify(name,m,p,c)?;
    if !v.has(m,"outputPalette") {return Ok(layer);}
    let chosen=indexed.colors(v.get(m,"outputPalette"),p)?;
    return Ok(Pattern{..layer,palette:chosen});
}
pub fn stepped(b:Bands,t:f64)->Paint {
    let start=b.stops.at_or(0,Stop{at:1f64,rgb:r.zero()});
    if !is_finite(t) || t<start.at {return Paint{rgb:r.zero(),amount:0f64};}
    let rim=b.rim.fold(fn(q)=>q,fn(u)=>start);
    if t<rim.at {return Paint{rgb:rim.rgb,amount:1f64};}
    var rgb:r.Point=start.rgb;
    for row in b.stops {if t>=row.at {rgb=row.rgb;}}
    return Paint{rgb:rgb,amount:1f64};
}
pub fn distance(name:String,x:f64,y:f64,level:f64)->f64 {
    if name=="contour" {return motifs.stripes(0f64,level);}
    if name=="stripes" {return motifs.stripes(x,y);}
    if name=="hatch" {return motifs.hatch(x,y);}
    if name=="chevrons" {return motifs.chevrons(x,y);}
    if name=="rings" {return motifs.rings(x,y);}
    if name=="dots" {return motifs.dots(x,y);}
    return motifs.checker(x,y);
}
fn byte(c:List<u32>,i:u32)->f64 {return f64_from_u32(c.at_or(i,0))/255f64;}
pub fn raster(t:mask.Texture,x:f64,y:f64,time:f64)->Paint {
    let pick=fx.texel(t.image,mask.uv(x,y),t.offset,t.scale,time);
    if pick.offset<0f64 {return Paint{rgb:r.zero(),amount:0f64};}
    let bytes=t.frames.at_or(math.unsigned(pick.frame),[]);
    let k=math.unsigned(pick.offset);
    let c=r.point(byte(bytes,k),byte(bytes,k+1),byte(bytes,k+2));
    return Paint{rgb:c,amount:if t.image.channels==4f64 {byte(bytes,k+3)} else {1f64}};
}
pub fn slots(t:indexed.Raster,x:f64,y:f64,time:f64)->Paint {
    let pix=indexed.read(t,x,y,time);
    return Paint{rgb:pix.rgb,amount:pix.amount};
}
