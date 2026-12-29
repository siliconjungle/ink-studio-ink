module Studio.PaletteFields;
import "portcolor_palette_controls.ink" as d;
import "portcolor_palette_colors.ink" as c;
import "portcolor_palette_plane.ink" as plane;
import "portcolor_palette_chroma.ink" as chroma;
import "portcolor_core.ink" as core;

record Hsv {disk:Bool,byBrightness:Bool,start:f64,span:f64,lo:f64,hi:f64,fixed:f64,}
record Axes {hue:Option<f64>,brightness:Option<f64>,saturation:Option<f64>,}
pub fn axes()->Axes {return Axes{hue:None,brightness:None,saturation:None};}
enum Model {Hsv(Hsv),Coverage(plane.Plane),Chroma(chroma.Paint),}
record Frame {
    kind:String,model:Model,palette:List<List<f64>>,outputPalette:List<List<f64>>,search:List<f64>,
}
record Program {first:Frame,timeline:d.Timeline,duration:f64,}
fn rectangular(values:List<d.Control>)->Result<Hsv,String> {
    let hue=d.endpoints(values,"hue",0f64,1f64);
    let start=hue.at_or(0,0f64);
    let span=hue.at_or(1,0f64)-start;
    let light=d.endpoints(values,"brightness",0f64,1f64);
    let lo=light.at_or(0,0f64);
    let hi=light.at_or(1,0f64);
    let sat=d.number(values,"saturation",1f64);
    if span<=0f64 || span>1f64+1e-12f64 || !core.unit(lo) || !core.unit(hi) || lo>hi || !core.unit(sat) {
        return Err("Use an increasing hue range up to one turn, ordered brightness in [0, 1], and saturation in [0, 1]");
    }
    return Ok(Hsv{disk:false,byBrightness:true,start:core.turn(start),span:core.sat(span),lo:lo,hi:hi,fixed:sat});
}
fn circular(config:d.Definition)->Result<Hsv,String> {
    let values=config.controls;
    let radial=config.radial.fold(fn(v)=>v,fn(n)=>"brightness");
    let range=d.endpoints(values,"range",0f64,1f64);
    let lo=range.at_or(0,0f64);
    let hi=range.at_or(1,0f64);
    let brightness=radial=="brightness";
    if (!brightness && radial!="saturation") || !core.unit(lo) || !core.unit(hi) {
        return Err("Use a brightness or saturation radius, radial endpoints in [0, 1], and a finite rotation in turns");
    }
    let fixed=d.number(values,if brightness {"saturation"} else {"brightness"},1f64);
    if d.has(values,radial) || !core.unit(fixed) {return Err("Set only the fixed axis in [0, 1]. Use range to control the radial axis");}
    return Ok(Hsv{disk:true,byBrightness:brightness,start:core.turn(d.number(values,"rotation",0f64)),span:1f64,lo:lo,hi:hi,fixed:fixed});
}
fn compile(config:d.Definition,reference:List<List<f64>>)->Result<Frame,String> {
    let kind=config.kind;
    let palette=d.get(config.controls,"palette").colors;
    if kind=="coverage" {
        let model=plane.prepare(config,reference)?;
        return Ok(Frame{kind:kind,model:Model.Coverage(model),palette:palette,outputPalette:model.output,search:[]});
    }
    let search=d.flatten(if length(reference)>0 {reference} else {palette});
    if kind=="complementary" || kind=="desaturation" {
        let model=chroma.prepare(config)?;
        return Ok(Frame{kind:kind,model:Model.Chroma(model),palette:palette,outputPalette:palette,search:search});
    }
    if length(palette)==0 {return Err("A palette field needs 1–48 palette swatches");}
    let hsv=(if kind=="polar" {circular(config)} else {rectangular(config.controls)})?;
    return Ok(Frame{kind:kind,model:Model.Hsv(hsv),palette:palette,outputPalette:palette,search:search});
}
fn validate(prior:Result<Bool,String>,config:d.Definition,reference:List<List<f64>>)->Result<Bool,String> {
    let ok=prior?;
    return compile(config,reference).map(fn(frame)=>true);
}
fn program(definition:d.Definition)->Result<Program,String> {
    let track=d.prepare(definition)?;
    let base=compile(track.base,[])?;
    if length(track.keys)==0 {return Ok(Program{first:base,timeline:track,duration:0f64});}
    let initial:Result<Bool,String>=Ok(true);
    let checked=foldl(track.keys,initial,fn(k)=>fn(out)=>
        validate(out,d.Definition{..track.base,controls:k.controls},track.reference))?;
    let start=d.at(track,0f64)?;
    let first=compile(start,track.reference)?;
    return Ok(Program{first:first,timeline:track,duration:track.duration});
}
pub fn hueBrightness(definition:d.Definition)->Result<Program,String> {
    if definition.kind!="hueBrightness" {return Err("Expected a hue–brightness field");}
    return program(definition);
}
pub fn polar(definition:d.Definition)->Result<Program,String> {
    if definition.kind!="polar" {return Err("Expected a polar field");}
    return program(definition);
}
pub fn coverage(definition:d.Definition)->Result<Program,String> {
    if definition.kind!="coverage" {return Err("Expected a coverage field");}
    return program(definition);
}
pub fn chromaField(definition:d.Definition)->Result<Program,String> {
    if definition.kind!="complementary" && definition.kind!="desaturation" {return Err("Unknown chroma field type or controls");}
    return program(definition);
}
pub fn frame(program:Program,seconds:f64)->Result<Frame,String> {
    if !is_finite(seconds) {return Err("Palette field time must be finite");}
    if seconds==0f64 || program.duration==0f64 {return Ok(program.first);}
    let current=d.at(program.timeline,seconds)?;
    return compile(current,program.timeline.reference);
}
fn hue(model:Hsv,u:f64,v:f64,override:Axes)->List<f64> {
    let controls=if model.disk {core.disk(u,v,model.start,model.lo,model.hi)}
        else {[model.start+model.span*core.sat(u),core.blend(model.lo,model.hi,core.sat(v))]};
    if length(controls)==0 {return [];}
    let h=override.hue.fold(fn(x)=>x,fn(n)=>controls.at_or(0,0f64));
    let radial=controls.at_or(1,0f64);
    let sat=override.saturation.fold(fn(x)=>x,fn(n)=>if model.byBrightness {model.fixed} else {radial});
    let light=override.brightness.fold(fn(x)=>x,fn(n)=>if model.byBrightness {radial} else {model.fixed});
    return core.hsv(h,sat,light);
}
record Sample {index:i32,rgb:List<f64>,error:f64,boundary:f64,}
fn slot(i:u32)->i32 {return i32_from_f64(f64_from_u32(i)).fold(fn(v)=>v,fn(e)=> -1);}
fn chooseColor(colors:List<List<f64>>,search:List<f64>,raw:List<f64>)->Sample {
    if length(raw)==0 || length(colors)==0 {return Sample{index: -1,rgb:raw,error:0f64,boundary:0f64};}
    let index=d.nearest(search,raw);
    return Sample{index:slot(index),rgb:colors.at_or(index,[]),error:0f64,boundary:0f64};
}
fn cover(model:plane.Plane,u:f64,v:f64,all:Bool)->Sample {
    let row=plane.evaluate(model,u,v,all || model.view=="boundary" || model.edgeWidth>0f64);
    return Sample{index:slot(row.index),rgb:model.output.at_or(plane.display(model,row),[]),error:row.error,boundary:row.boundary};
}
fn read(f:Frame,u:f64,v:f64,override:Axes,all:Bool)->Sample {
    return match f.model {
        Model.Hsv(h)=>chooseColor(f.palette,f.search,hue(h,u,v,override)),
        Model.Chroma(p)=>chooseColor(f.palette,f.search,chroma.paint(p,u,v)),
        Model.Coverage(p)=>cover(p,u,v,all),
    };
}
pub fn index(f:Frame,u:f64,v:f64)->Result<i32,String> {
    if !is_finite(u) || !is_finite(v) {return Err("Palette field coordinates must be finite");}
    if length(f.palette)==0 {return Err("Continuous chroma fields have no palette index");}
    return Ok(read(f,u,v,axes(),false).index);
}
pub fn sampleAxes(f:Frame,u:f64,v:f64,override:Axes)->Result<Option<List<f64>>,String> {
    if !is_finite(u) || !is_finite(v) {return Err("Palette field coordinates must be finite");}
    let rgb=read(f,u,v,override,false).rgb;
    return Ok(if length(rgb)==0 {None} else {Some(rgb)});
}
pub fn sample(f:Frame,u:f64,v:f64)->Result<Option<List<f64>>,String> {return sampleAxes(f,u,v,axes());}
pub fn measure(f:Frame,u:f64,v:f64)->Result<plane.Measurement,String> {
    if !is_finite(u) || !is_finite(v) {return Err("Palette field coordinates must be finite");}
    return match f.model {
        Model.Coverage(p)=>Ok(plane.evaluate(p,u,v,true)),
        Model.Hsv(h)=>Err("Only coverage fields measure distances"),
        Model.Chroma(p)=>Err("Only coverage fields measure distances"),
    };
}
record Raster {
    w:u32,h:u32,rgb:List<u32>,indices:Option<List<i32>>,palette:Option<List<List<f64>>>,alpha:Option<List<u32>>,
    outputPalette:Option<List<List<f64>>>,errors:Option<List<f32>>,boundaries:Option<List<f32>>,
}
record Pixels {rgb:Buffer<u32>,indices:Buffer<i32>,alpha:Buffer<u32>,errors:Buffer<f32>,boundaries:Buffer<f32>,}
fn append(a:Pixels,s:Sample,indexed:Bool,disk:Bool,diagnostic:Bool)->Pixels {
    let word=if length(s.rgb)==0 {0} else {c.packed(s.rgb)};
    let rgb=a.rgb.push(wrapping_shr(word,16)).push(wrapping_shr(word,8)&255).push(word&255);
    return Pixels{rgb:rgb,indices:if indexed {a.indices.push(s.index)} else {a.indices},
        alpha:if disk {a.alpha.push(if s.index<0 {0} else {255})} else {a.alpha},
        errors:if diagnostic {a.errors.push(f32_from_f64(s.error))} else {a.errors},
        boundaries:if diagnostic {a.boundaries.push(f32_from_f64(s.boundary))} else {a.boundaries}};
}
fn pixel(f:Frame,w:u32,h:u32,i:u32)->Sample {
    let uv=core.coords(f64_from_u32(rem_or(i,w,0)),f64_from_u32(quot_or(i,w,0)),f64_from_u32(w),f64_from_u32(h),f.kind=="polar");
    return read(f,uv.at_or(0,0f64),uv.at_or(1,0f64),axes(),true);
}
pub fn image(f:Frame,w:u32,h:u32)->Result<Raster,String> {
    if !d.size(w,h) {return Err("Palette field raster needs positive integer dimensions and at most 1,048,576 pixels");}
    let disk=f.kind=="polar";
    let diagnostic=f.kind=="coverage";
    let indexed=length(f.palette)>0;
    let start=Pixels{rgb:Buffer.empty(),indices:Buffer.empty(),alpha:Buffer.empty(),errors:Buffer.empty(),boundaries:Buffer.empty()};
    let out=repeat_until(w*h,start,fn(a)=>false,fn(i)=>fn(a)=>append(a,pixel(f,w,h,i),indexed,disk,diagnostic));
    return Ok(Raster{w:w,h:h,rgb:out.rgb.freeze(),indices:if indexed {Some(out.indices.freeze())} else {None},
        palette:if indexed {Some(f.palette)} else {None},alpha:if disk {Some(out.alpha.freeze())} else {None},
        outputPalette:if diagnostic {Some(f.outputPalette)} else {None},
        errors:if diagnostic {Some(out.errors.freeze())} else {None},
        boundaries:if diagnostic {Some(out.boundaries.freeze())} else {None}});
}
pub fn raster(program:Program,w:u32,h:u32,seconds:f64)->Result<Raster,String> {
    let current=frame(program,seconds)?;
    return image(current,w,h);
}
