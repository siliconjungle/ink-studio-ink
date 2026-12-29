module Studio.PaletteRamp;
import "portcolor_palette_controls.ink" as d;
import "portcolor_palette_colors.ink" as c;
import "portcolor_core.ink" as core;
import "js_math.ink" as math;

record Spectrum {start:f64,span:f64,saturation:f64,brightness:f64,closed:Bool,}
record Primary {stops:List<List<f64>>,lab:List<List<f64>>,accentAt:f64,layout:f64,}
record Gray {range:List<f64>,metric:String,lightness:List<f64>,outputLightness:List<f64>,}
enum Model {Spectrum(Spectrum),Primary(Primary),Grayscale(Gray),}
record Frame {kind:String,model:Model,outputPalette:List<List<f64>>,search:List<f64>,steps:u32,}
record Program {first:Frame,timeline:d.Timeline,duration:f64,}
fn spectrum(values:List<d.Control>,layout:List<d.Control>)->Result<Model,String> {
    let hue=d.endpoints(values,"hue",0f64,1f64);
    let start=hue.at_or(0,0f64);
    let span=hue.at_or(1,0f64)-start;
    let saturation=d.number(values,"saturation",1f64);
    let brightness=d.number(values,"brightness",1f64);
    if math.abs(span)>1f64+1e-12f64 || !core.unit(saturation) || !core.unit(brightness) {
        return Err("Spectrum ramps need a hue span of at most one turn and saturation and brightness in [0, 1]");
    }
    let base=d.endpoints(layout,"hue",0f64,1f64);
    let closed=math.abs(base.at_or(1,0f64)-base.at_or(0,0f64))>=1f64-1e-12f64;
    return Ok(Model.Spectrum(Spectrum{start:core.turn(start),span:core.bound(span,-1f64,1f64),
        saturation:saturation,brightness:brightness,closed:closed}));
}
fn primary(values:List<d.Control>,layout:List<d.Control>)->Result<Model,String> {
    let at=d.number(values,"accentAt",0.5f64);
    if at<=0f64 || at>=1f64 {return Err("Primary accent position must be between 0 and 1");}
    if !d.has(values,"accent") {return Err("Primary ramps need an accent color");}
    let stops=[d.stop(values,"shadow",c.rgb(0)),d.stop(values,"accent",[]),d.stop(values,"highlight",c.rgb(0xffffff))];
    return Ok(Model.Primary(Primary{stops:stops,lab:stops.map(fn(rgb)=>c.lab(rgb)),accentAt:at,layout:d.number(layout,"accentAt",at)}));
}
fn light(rgb:List<f64>)->f64 {return c.lab(rgb).at_or(0,0f64);}
fn grayscale(config:d.Definition,palette:List<List<f64>>,reference:List<List<f64>>)->Result<Model,String> {
    let metric=config.metric.fold(fn(v)=>v,fn(n)=>"nearest");
    let range=d.endpoints(config.controls,"range",0f64,1f64);
    let low=range.at_or(0,0f64);
    let high=range.at_or(1,0f64);
    if (metric!="nearest" && metric!="lightness") || !core.unit(low) || !core.unit(high) || low>high {
        return Err("Grayscale ramps need a palette, nearest or lightness metric and ordered gray endpoints in [0, 1]");
    }
    if length(palette)==0 {return Err("A palette field needs 1–48 palette swatches");}
    let output=palette.map(fn(rgb)=>light(rgb));
    let lg=if length(reference)>0 {reference.map(fn(rgb)=>light(rgb))} else {output};
    return Ok(Model.Grayscale(Gray{metric:metric,range:range,lightness:lg,outputLightness:output}));
}
fn primaryAt(p:Primary,t:f64)->List<f64> {
    if t==0f64 {return p.stops.at_or(0,[]);}
    if t==p.accentAt {return p.stops.at_or(1,[]);}
    if t==1f64 {return p.stops.at_or(2,[]);}
    let i:u32=if t<p.accentAt {0} else {1};
    let u=if i==0 {t/p.accentAt} else {(t-p.accentAt)/(1f64-p.accentAt)};
    return c.gamut(d.mixLab(p.lab.at_or(i,[]),p.lab.at_or(i+1,[]),u));
}
fn gray(g:Gray,t:f64)->List<f64> {
    let n=core.blend(g.range.at_or(0,0f64),g.range.at_or(1,0f64),t);
    return [n,n,n];
}
fn paint(model:Model,t:f64)->List<f64> {
    return match model {
        Model.Spectrum(s)=>core.hsv(s.start+s.span*t,s.saturation,s.brightness),
        Model.Primary(p)=>primaryAt(p,t),
        Model.Grayscale(g)=>gray(g,t),
    };
}
fn position(model:Model,i:f64,count:f64)->f64 {
    return match model {
        Model.Spectrum(s)=>i/(if s.closed {count} else {count-1f64}),
        Model.Primary(p)=>if count>=3f64 && i==core.step_index(p.layout,count,true) {p.accentAt} else {i/(count-1f64)},
        Model.Grayscale(g)=>i/(count-1f64),
    };
}
fn constrained(raw:List<f64>,palette:List<List<f64>>,search:List<f64>)->List<f64> {
    return if length(palette)>0 {palette.at_or(d.nearest(search,raw),[])} else {raw};
}
fn readModel(config:d.Definition,palette:List<List<f64>>,reference:List<List<f64>>,layout:List<d.Control>)->Result<Model,String> {
    if config.kind=="grayscale" {return grayscale(config,palette,reference);}
    if config.kind=="primary" {return primary(config.controls,layout);}
    return spectrum(config.controls,layout);
}
fn make(config:d.Definition,reference:List<List<f64>>,layout:List<d.Control>)->Result<Frame,String> {
    let steps=config.steps.fold(fn(v)=>v,fn(n)=>[]);
    let count=steps.at_or(0,0);
    let palette=d.get(config.controls,"palette").colors;
    let search=d.flatten(if length(reference)>0 {reference} else {palette});
    let model=readModel(config,palette,reference,layout)?;
    // Keep the base accent slot and full-turn layout stable when keys move
    // the accent or change the hue span. Match against the original sites.
    let n=f64_from_u32(count);
    var swatches:Buffer<List<f64>>=Buffer.empty();
    for i in c.series(count) {
        let t=position(model,f64_from_u32(i),n);
        let rgb=paint(model,t);
        swatches=swatches.push(constrained(rgb,palette,search));
    }
    let output=if count==0 {palette} else {swatches.freeze()};
    return Ok(Frame{kind:config.kind,model:model,outputPalette:output,search:search,steps:count});
}
fn validate(prior:Result<Bool,String>,track:d.Timeline,k:d.Key)->Result<Bool,String> {
    let ok=prior?;
    // The base fixes the step count. Validate each key's model eagerly,
    // then compute the actual swatches only when the frame is requested.
    let config=d.Definition{..track.base,controls:k.controls};
    let palette=d.get(k.controls,"palette").colors;
    return readModel(config,palette,track.reference,track.base.controls).map(fn(v)=>true);
}
fn prepare(definition:d.Definition)->Result<d.Timeline,String> {
    let kind=definition.kind;
    if kind!="primary" && kind!="spectrum" && kind!="grayscale" {return Err("Unknown palette ramp type or controls");}
    let track=d.prepare(definition)?;
    let steps=definition.steps.fold(fn(v)=>v,fn(n)=>[]);
    let count=steps.at_or(0,0);
    if definition.steps!=None && (length(steps)!=1 || count<2 || count>48) {
        return Err("Palette ramp steps must be an integer from 2 to 48");
    }
    if length(track.keys)>0 {
        let base=readModel(track.base,d.get(track.base.controls,"palette").colors,[],track.base.controls)?;
        let start:Result<Bool,String>=Ok(true);
        let checked=foldl(track.keys,start,fn(k)=>fn(out)=>validate(out,track,k))?;
    }
    return Ok(track);
}
pub fn ramp(definition:d.Definition)->Result<Program,String> {
    let track=prepare(definition)?;
    let config=d.at(track,0f64)?;
    let first=make(config,track.reference,track.base.controls)?;
    return Ok(Program{first:first,timeline:track,duration:track.duration});
}
pub fn frame(program:Program,seconds:f64)->Result<Frame,String> {
    if !is_finite(seconds) {return Err("Palette field time must be finite");}
    if seconds==0f64 || program.duration==0f64 {return Ok(program.first);}
    let config=d.at(program.timeline,seconds)?;
    return make(config,program.timeline.reference,program.timeline.base.controls);
}
fn nearest(levels:List<f64>,goal:f64)->u32 {
    var best:f64=math.infinity();
    var slot:u32=0;
    var i:u32=0;
    for value in levels {
        let error=math.abs(value-goal);
        if error<best {best=error;slot=i;}
        i=i+1;
    }
    return slot;
}
fn pick(g:Gray,search:List<f64>,target:List<f64>)->u32 {
    if g.metric=="nearest" {return d.nearest(search,target);}
    return nearest(g.lightness,light(target));
}
fn grayModel(f:Frame)->Result<Gray,String> {
    return match f.model {
        Model.Grayscale(g)=>Ok(g),
        Model.Primary(p)=>Err("Expected a grayscale ramp"),
        Model.Spectrum(s)=>Err("Expected a grayscale ramp"),
    };
}
pub fn index(f:Frame,t:f64)->Result<u32,String> {
    if !is_finite(t) {return Err("Palette ramp coordinate must be finite");}
    let g=grayModel(f)?;
    return Ok(pick(g,f.search,gray(g,core.sat(t))));
}
fn color(f:Frame,t:f64)->List<f64> {
    if f.steps>0 {return f.outputPalette.at_or(c.index(core.step_index(t,f64_from_u32(f.steps),false)),[]);}
    let raw=paint(f.model,t);
    return match f.model {
        Model.Grayscale(g)=>f.outputPalette.at_or(pick(g,f.search,raw),[]),
        Model.Primary(p)=>constrained(raw,f.outputPalette,f.search),
        Model.Spectrum(s)=>constrained(raw,f.outputPalette,f.search),
    };
}
pub fn sample(f:Frame,t:f64)->Result<List<f64>,String> {
    if !is_finite(t) {return Err("Palette ramp coordinate must be finite");}
    return Ok(color(f,core.sat(t)));
}
record Measurement {index:u32,color:List<f64>,gray:f64,targetLightness:f64,swatchLightness:f64,error:f64,}
pub fn measure(f:Frame,t:f64)->Result<Measurement,String> {
    if !is_finite(t) {return Err("Palette ramp coordinate must be finite");}
    let g=grayModel(f)?;
    let target=gray(g,core.sat(t));
    let n=target.at_or(0,0f64);
    let l=light(target);
    let i=if g.metric=="nearest" {d.nearest(f.search,target)} else {nearest(g.lightness,l)};
    let row=f.outputPalette.at_or(i,[]);
    let error=if g.metric=="nearest" {core.gray_error(n,row.at_or(0,0f64),row.at_or(1,0f64),row.at_or(2,0f64))}
        else {math.abs(g.lightness.at_or(i,0f64)-l)};
    return Ok(Measurement{index:i,color:row,gray:n,targetLightness:l,swatchLightness:g.outputLightness.at_or(i,0f64),error:error});
}
record Band {index:u32,startPixel:u32,endPixel:u32,}
record Swatch {index:u32,rgb:List<f64>,lightness:f64,pixels:u32,}
record Report {kind:String,metric:String,range:List<f64>,width:u32,swatches:List<Swatch>,bands:List<Band>,}
record Totals {counts:Buffer<u32>,bands:Buffer<Band>,}
fn add(a:Totals,i:u32,slot:u32)->Totals {
    let count=a.counts.at_or(slot,0);
    let n=a.bands.len();
    let row=Band{index:slot,startPixel:i,endPixel:i+1};
    if n==0 {return Totals{counts:a.counts.set(slot,count+1),bands:a.bands.push(row)};}
    let prior=a.bands.at_or(n-1,row);
    let next=if prior.index==slot {a.bands.set(n-1,Band{..prior,endPixel:i+1})} else {a.bands.push(row)};
    return Totals{counts:a.counts.set(slot,count+1),bands:next};
}
pub fn report(f:Frame,width:u32)->Result<Report,String> {
    if width<1 || width>4096 {return Err("A grayscale report needs a width from 1 to 4096 pixels");}
    let g=grayModel(f)?;
    let start=Totals{counts:buffer_fill(length(f.outputPalette),0),bands:Buffer.empty()};
    let totals=repeat_until(width,start,fn(out)=>false,fn(i)=>fn(out)=>
        add(out,i,pick(g,f.search,gray(g,core.pixel(f64_from_u32(i),f64_from_u32(width))))));
    let counts=totals.counts.freeze();
    let rows=f.outputPalette.map_indexed(fn(i)=>fn(rgb)=>Swatch{index:i,rgb:rgb,
        lightness:g.outputLightness.at_or(i,0f64),pixels:counts.at_or(i,0)});
    return Ok(Report{kind:f.kind,metric:g.metric,range:g.range,width:width,swatches:rows,bands:totals.bands.freeze()});
}
record Raster {w:u32,h:u32,rgb:List<u32>,outputPalette:Option<List<List<f64>>>,}
fn append(word:u32,rgb:Buffer<u32>)->Buffer<u32> {
    return rgb.push(wrapping_shr(word,16)).push(wrapping_shr(word,8)&255).push(word&255);
}
pub fn image(f:Frame,w:u32,h:u32)->Result<Raster,String> {
    if !d.size(w,h) {return Err("Palette field raster needs positive integer dimensions and at most 1,048,576 pixels");}
    let row=c.series(w).map(fn(i)=>c.packed(color(f,core.pixel(f64_from_u32(i),f64_from_u32(w)))));
    let initial:Buffer<u32>=Buffer.empty();
    let bytes=repeat_until(h,initial,fn(out)=>false,fn(i)=>fn(out)=>foldl(row,out,fn(word)=>fn(v)=>append(word,v)));
    return Ok(Raster{w:w,h:h,rgb:bytes.freeze(),outputPalette:if length(f.outputPalette)==0 {None} else {Some(f.outputPalette)}});
}
pub fn raster(program:Program,w:u32,h:u32,seconds:f64)->Result<Raster,String> {
    let current=frame(program,seconds)?;
    return image(current,w,h);
}
