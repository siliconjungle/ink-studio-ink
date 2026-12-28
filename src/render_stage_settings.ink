module Studio.RenderStageSettings;

import "std:json" as json;
import "render_field_query.ink" as query;
import "render_color_stages.ink" as c;
import "pixel_values.ink" as v;
import "pixel_look.ink" as pixel;
import "surface_look.ink" as read;
import "surface_palette.ink" as swatches;
import "portcolor_palette.ink" as colors;
import "rig.ink" as r;
import "render_stage_stops.ink" as stops;
import "render_stage_ranks.ink" as noise;
import "render_shadow_art.ink" as art;

// Read the display RGB subset of color-stack.js and pixel-look.js
// after resolving a look asset. Reject unsupported color spaces,
// swatch permissions and baked operations explicitly.
record Resources {paint:read.Palette,tiles:List<noise.Tile>,}
pub fn resources()->Resources {return Resources{paint:read.Palette{colors:[],roles:[]},tiles:[]};}
record Stack {steps:List<pixel.Step>,amount:f64,}
fn unit(n:f64)->Bool {return n>=0f64 && n<=1f64;}
fn option(m:List<json.Member>,k:String,otherwise:String)->String {
    return json.lookup(m,k).fold(fn(raw)=>v.text(raw),fn(unit)=>otherwise);
}
fn finite(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn triple(p:r.Point)->c.RGB {return c.rgb(p.x,p.y,p.z);}
fn allowed(name:String)->List<String> {
    if name=="curves" {return ["curves"];}
    if name=="exposure" {return ["stops"];}
    if name=="contrast" {return ["factor","pivot"];}
    if name=="saturation" {return ["factor"];}
    if name=="hue" {return ["degrees"];}
    if name=="channelMix" {return ["matrix","offset"];}
    if name=="oklabChroma" {return ["correction","maxShift"];}
    if name=="swatchReplace" {return ["replacements"];}
    return [];
}
fn replacements(raw:json.Json)->Result<List<pixel.Replacement>,String> {
    let rows=v.fields(raw);
    if !query.object(raw) || length(rows)>48 {return Err("Expected up to 48 literal replacements");}
    var out:List<pixel.Replacement>=[];
    var valid:Bool=true;
    for row in rows {
        let a=swatches.literal(row.key).fold(fn(n)=>n,fn(unit)=>16777216);
        let b=swatches.literal(v.text(row.value)).fold(fn(n)=>n,fn(unit)=>16777216);
        let seen=foldl(out,false,fn(p)=>fn(found)=>found || p.from==a);
        valid=valid && a<16777216 && b<16777216 && !seen;
        out=out.concat([pixel.Replacement{from:a,to:b}]);
    }
    if !valid {return Err("Invalid or duplicate replacement swatch");}
    return Ok(out);
}
fn matrix(step:pixel.Step,m:List<json.Member>)->Result<pixel.Step,String> {
    let mixing=step.kind=="channelMix";
    let rows=v.items(v.get(m,if mixing {"matrix"} else {"correction"})).map(fn(raw)=>read.vector(raw));
    let offset=json.lookup(m,"offset").fold(fn(x)=>read.vector(x),fn(unit)=>r.zero());
    if !finite(offset) || !foldl(rows,true,fn(p)=>fn(ok)=>ok && finite(p)) {return Err("Expected finite color triples");}
    let scale=read.value(m,"maxShift",0.14f64);
    return Ok(pixel.Step{..step,matrix:rows.map(fn(p)=>triple(p)),offset:triple(offset),factor:scale});
}
fn operation(name:String,m:List<json.Member>,paint:read.Palette)->Result<pixel.Step,String> {
    if name=="curves" {
        let paths=stops.prepare(v.get(m,"curves"),paint);
        return match paths {
            Ok(rows)=>Ok(pixel.Step{..pixel.step(name,0f64),paths:rows}),Err(issue)=>Err(issue),
        };
    }
    if name=="channelMix" || name=="oklabChroma" {return matrix(pixel.step(name,0f64),m);}
    if name=="swatchReplace" {
        let pairs=replacements(v.get(m,"replacements"))?;
        return Ok(pixel.Step{..pixel.step(name,0f64),replacements:pairs});
    }
    let key=if name=="exposure" {"stops"} else {if name=="hue" {"degrees"} else {"factor"}};
    let step=pixel.step(name,v.number(v.get(m,key)));
    return Ok(pixel.Step{..step,pivot:read.value(m,"pivot",0.5f64)});
}
fn step(m:List<json.Member>,raw:pixel.Step)->Result<pixel.Step,String> {
    let name=option(m,"type","");
    let extras=allowed(name);
    if length(extras)==0 || !v.only(m,["id","type","amount","enabled"].concat(extras)) {
        return Err("Unsupported driven display step or property");
    }
    let amount=read.value(m,"amount",1f64);
    let flag=v.get(m,"enabled");
    if !unit(amount) || (v.has(m,"enabled") && flag!=json.boolean(true) && flag!=json.boolean(false)) {
        return Err("A driven step needs a unit amount and a boolean enabled switch");
    }
    if !pixel.validStep(raw) {return Err("Invalid color-stack operation");}
    return Ok(pixel.Step{..raw,amount:if flag==json.boolean(false) {0f64} else {amount}});
}
record Steps {rows:List<pixel.Step>,ids:List<String>,}
fn append(s:Steps,m:List<json.Member>,ready:Result<pixel.Step,String>)->Result<Steps,String> {
    let raw=ready?;
    let item=step(m,raw)?;
    var ids:List<String>=s.ids;
    if v.has(m,"id") {
        let id=v.text(v.get(m,"id"));
        if !query.named(id) || foldl(ids,false,fn(x)=>fn(yes)=>yes || id==x) {return Err("Invalid or repeated step id");}
        ids=ids.concat([id]);
    }
    return Ok(Steps{ids:ids,rows:if item.amount==0f64 {s.rows} else {s.rows.concat([item])}});
}
pub fn stack(raw:json.Json)->Result<Stack,String> {return stackFrom(raw,resources().paint);}
pub fn stackFrom(raw:json.Json,paint:read.Palette)->Result<Stack,String> {
    let m=v.fields(raw);
    let amount=read.value(m,"amount",1f64);
    if !unit(amount) || !v.only(m,["name","steps","amount"]) || !query.named(option(m,"name","")) {
        return Err("Expected a named display stack with a unit amount");
    }
    let items=json.elements(v.get(m,"steps")).map_err(fn(e)=>"Expected a step list")?;
    if length(items)>64 {return Err("A display stack has at most 64 steps");}
    var rows:Result<Steps,String>=Ok(Steps{rows:[],ids:[]});
    for item in items {
        let fields=v.fields(item);
        let rawStep=operation(option(fields,"type",""),fields,paint);
        rows=match rows {Ok(s)=>append(s,fields,rawStep),Err(e)=>Err(e),};
    }
    let all=rows?;
    return Ok(Stack{steps:all.rows,amount:amount});
}

fn packed(raw:json.Json)->u32 {
    let text=v.text(raw);
    if text!="" {return swatches.literal(text).fold(fn(n)=>n,fn(unit)=>16777216);}
    let p=read.vector(raw);
    if !unit(p.x) || !unit(p.y) || !unit(p.z) {return 16777216;}
    return c.byte(p.x)*65536+c.byte(p.y)*256+c.byte(p.z);
}
fn contains(words:List<u32>,n:u32)->Bool {return foldl(words,false,fn(word)=>fn(hit)=>hit || n==word);}
fn selected(raw:json.Json,paint:read.Palette)->List<u32> {
    let color=packed(raw);
    if color<=16777215 {return [color];}
    let slots=read.selectSlots(paint,raw);
    if length(slots)==0 {return [16777216];}
    return slots.map(fn(slot)=>paint.colors.at_or(v.word(slot,4294967295),16777216));
}
fn swatchList(a:json.Json,paint:read.Palette)->Result<List<u32>,String> {
    let items=json.elements(a).map_err(fn(e)=>"Expected a display swatch list")?;
    if length(items)>48 {return Err("Too many swatches");}
    var out:List<u32>=[];
    for item in items {
        for rgb in selected(item,paint) {
            if length(out)<=48 && !contains(out,rgb) {out=out.concat([rgb]);}
        }
    }
    if length(out)>48 || !foldl(out,true,fn(word)=>fn(ok)=>ok && word<=16777215) {
        return Err("Expected hex, RGB, role or palette swatches");
    }
    return Ok(out);
}
fn ranks(checker:Bool)->List<f32> {
    if checker {return [0.25,0.75,0.75,0.25];}
    var out:Buffer<f32>=Buffer.empty();
    for y in 0..4 {for x in 0..4 {out=out.push(f32_from_f64(colors.bayer(x,y)));}}
    return out.freeze();
}
fn tile(p:c.Palette,raw:json.Json,tiles:List<noise.Tile>)->Result<c.Palette,String> {
    let m=v.fields(raw);
    let pattern=option(m,"pattern","bayer");
    let strength=read.value(m,"strength",0f64);
    let seed=read.value(m,"seed",0f64);
    if !query.object(raw) || !v.only(m,["pattern","strength","seed"]) || !unit(strength) || !art.safe(seed) ||
        (pattern!="bayer" && pattern!="none" && pattern!="checker" && pattern!="blue-noise") {
        return Err("Unsupported dither settings");
    }
    if pattern=="blue-noise" && strength>0f64 {
        let patternTile=noise.acquire(tiles,seed)?;
        return Ok(c.Palette{..p,width:32,height:32,ranks:patternTile.thresholds,amount:strength});
    }
    let checker=pattern=="checker";
    let size:u32=choose(checker,2,4);
    return Ok(c.Palette{..p,width:size,height:size,ranks:ranks(checker),amount:if pattern=="none" {0f64} else {strength}});
}
pub fn palette(raw:json.Json)->Result<c.Palette,String> {return paletteFrom(raw,resources());}
pub fn paletteFrom(raw:json.Json,assets:Resources)->Result<c.Palette,String> {
    let m=v.fields(raw);
    if !query.object(raw) || !v.only(m,["match","palette","reserved","dither"]) || option(m,"match","rgb")!="rgb" {
        return Err("Expected a stage RGB palette without source selection");
    }
    let explicit=v.get(m,"palette");
    if explicit==json.null() && length(assets.paint.colors)>48 {return Err("Too many scene swatches");}
    let entries=if explicit==json.null() {
        json.array(assets.paint.colors.map_indexed(fn(i)=>fn(word)=>read.slotNumber(i)))
    } else {explicit};
    let swatch=swatchList(entries,assets.paint)?;
    let reserved=swatchList(json.lookup(m,"reserved").fold(fn(value)=>value,fn(unit)=>json.array([])),assets.paint)?;
    let enabled=swatch.filter(fn(rgb)=>!contains(reserved,rgb));
    let packedWords=enabled.concat(reserved);
    if length(enabled)==0 || length(packedWords)>48 {return Err("Expected 1 to 48 swatches with at least one candidate");}
    let base=c.Palette{count:length(enabled),packed:packedWords,width:0,height:0,ranks:[],amount:0f64};
    return tile(base,json.lookup(m,"dither").fold(fn(d)=>d,fn(unit)=>json.object([])),assets.tiles);
}
