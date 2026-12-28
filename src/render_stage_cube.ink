module Studio.RenderStageCube;

import "std:json" as json;
import "pixel_values.ink" as v;
import "pixel_look.ink" as pixel;
import "render_color_stages.ink" as c;
import "render_stage_colors.ink" as colors;
import "render_stage_space.ink" as space;

// color-lut.js normalize, prepare, sample and apply. A scene table has
// red as its fastest axis. Its numeric domain is independent of the
// renderer's 25 cubed output lattice and its RGBA8 quantization.
record Lookup {title:Option<String>,cube:pixel.Cube,color:Option<space.Contract>,}
fn header(m:List<json.Member>)->Bool {
    if !v.only(m,["format","version","title","size","interpolation","domainMin","domainMax","domainPolicy","color","data"]) {
        return false;
    }
    if colors.name(m,"format","ink-studio/lut")!="ink-studio/lut" {return false;}
    if v.has(m,"version") && v.number(v.get(m,"version"))!=1f64 {return false;}
    return !v.has(m,"title") || json.as_text(v.get(m,"title")).fold(fn(s)=>true,fn(e)=>false);
}
fn limits(m:List<json.Member>,key:String,defaultValue:f64)->c.RGB {
    if !v.has(m,key) {return colors.triple(defaultValue);}
    return colors.rgb(v.get(m,key));
}
fn cell(values:List<json.Json>,i:u32)->c.RGB {
    let offset=3*i;
    return c.rgb(v.number(values.at_or(offset,json.null())),v.number(values.at_or(offset+1,json.null())),
        v.number(values.at_or(offset+2,json.null())));
}
fn data(raw:json.Json,size:u32)->Result<List<c.RGB>,String> {
    let words=v.items(raw);
    let rows=size*size*size;
    if length(words)!=rows*3 {return Err("Expected an RGB triple in each table cell");}
    let values:Buffer<c.RGB>=repeat_until(rows,Buffer.empty(),fn(a)=>false,fn(i)=>fn(a)=>a.push(cell(words,i)));
    let saved=values.freeze();
    if !foldl(saved,true,fn(rgb)=>fn(ok)=>ok && space.finite(rgb)) {return Err("Expected finite table entries");}
    return Ok(saved);
}
fn read(m:List<json.Member>)->Result<pixel.Cube,String> {
    let size=v.word(v.get(m,"size"),256);
    if size<2 || size>256 {return Err("Expected a table size from 2 to 256");}
    let mode=colors.name(m,"interpolation","tetrahedral");
    if mode!="tetrahedral" && mode!="trilinear" {return Err("Unknown table interpolation");}
    let bounds=space.Profile{..space.working(),lo:limits(m,"domainMin",0f64),hi:limits(m,"domainMax",1f64)};
    let policy=colors.name(m,"domainPolicy","clamp");
    if !space.valid(bounds) || (policy!="clamp" && policy!="extrapolate" && policy!="error") {
        return Err("Invalid table domain");
    }
    let rows=data(v.get(m,"data"),size)?;
    return Ok(pixel.Cube{size:size,lo:bounds.lo,hi:bounds.hi,policy:policy,data:rows,trilinear:mode=="trilinear"});
}
pub fn prepare(raw:json.Json)->Result<Lookup,String> {
    let m=v.fields(raw);
    if !header(m) {return Err("Unsupported Ink Studio lookup format, version or field");}
    let table=read(m)?;
    let color=colors.option(m)?;
    let title:Option<String>=if v.has(m,"title") {Some(v.text(v.get(m,"title")))} else {None};
    return Ok(Lookup{title:title,cube:table,color:color});
}
fn step(t:Lookup)->pixel.Step {
    return pixel.Step{..pixel.step("lut",0f64),lut:t.cube,color:t.color};
}
pub fn sample(t:Lookup,input:c.RGB)->Result<c.RGB,String> {
    let out=pixel.lookup(t.cube,input);
    if !space.finite(out) {return Err("Color outside the table domain");}
    return Ok(out);
}
pub fn apply(t:Lookup,input:c.RGB)->Result<c.RGB,String> {
    return pixel.checkedStack([step(t)],input,0,1f64);
}
