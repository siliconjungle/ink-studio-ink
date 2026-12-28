module Studio.RenderStageSettings;

import "std:json" as json;
import "render_field_query.ink" as query;
import "render_color_stages.ink" as c;
import "render_stage_cube.ink" as table;
import "render_stage_colors.ink" as spaces;
import "render_stage_space.ink" as space;
import "render_stage_recipe.ink" as recipe;
import "pixel_values.ink" as v;
import "pixel_look.ink" as pixel;
import "surface_look.ink" as read;
import "surface_palette.ink" as swatches;
import "portcolor_palette.ink" as colors;
import "rig.ink" as r;
import "render_stage_stops.ink" as stops;
import "render_stage_ranks.ink" as noise;
import "render_shadow_art.ink" as art;

// Read RGB operations from color-stack.js and pixel-look.js after
// resolving a look asset. Indexed remaps remain palette operations.
record Resources {paint:read.Palette,tiles:List<noise.Tile>,}
pub fn resources()->Resources {return Resources{paint:read.Palette{colors:[],roles:[]},tiles:[]};}
record Stack {steps:List<pixel.Step>,amount:f64,}
fn unit(n:f64)->Bool {return n>=0f64 && n<=1f64;}
fn option(m:List<json.Member>,k:String,otherwise:String)->String {
    return json.lookup(m,k).fold(fn(raw)=>v.text(raw),fn(unit)=>otherwise);
}
fn finite(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn triple(p:r.Point)->c.RGB {return c.rgb(p.x,p.y,p.z);}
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
fn declaredCurve(doc:json.Json,paint:read.Palette,contract:json.Json)->Result<pixel.Step,String> {
    let color=spaces.settings(contract)?;
    let paths=stops.prepareIn(doc,paint,Some(color.output))?;
    return Ok(pixel.Step{..pixel.step("curves",0f64),paths:paths,color:Some(color)});
}
fn operation(name:String,m:List<json.Member>,paint:read.Palette)->Result<pixel.Step,String> {
    if name=="lut" {
        let parsed=table.prepare(v.get(m,"lut"));
        return match parsed {Ok(t)=>Ok(table.step(t)),Err(e)=>Err(e),};
    }
    if name=="curves" {
        let doc=v.get(m,"curves");
        if v.has(m,"color") {return declaredCurve(doc,paint,v.get(m,"color"));}
        if v.has(v.fields(doc),"color") {return declaredCurve(doc,paint,v.get(v.fields(doc),"color"));}
        let paths=stops.prepare(doc,paint);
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
    if name=="paletteRemap" {return Err("Render stages require RGB color transfers");}
    let amount=read.value(m,"amount",1f64);
    let flag=v.get(m,"enabled");
    let color:Result<Option<space.Contract>,String>=if name=="curves" || !v.has(m,"color") {Ok(raw.color)} else {spaces.option(m)};
    let chosen=color?;
    let active=pixel.Step{..raw,color:chosen,
        amount:if flag==json.boolean(false) {0f64} else {amount}};
    if !pixel.validStep(active) {return Err("Invalid color-stack operation");}
    return Ok(active);
}
fn append(previous:List<pixel.Step>,m:List<json.Member>,ready:Result<pixel.Step,String>)->Result<List<pixel.Step>,String> {
    let raw=ready?;
    let item=step(m,raw)?;
    return Ok(if item.amount==0f64 {previous} else {previous.concat([item])});
}
fn fallback(s:Stack,source:Result<Stack,String>)->Result<Stack,String> {
    let tableStep=s.steps.at_or(0,pixel.step("",0f64));
    let next=match source {
        Ok(stack)=>pixel.Fallback{strength:stack.amount,error:""},
        Err(e)=>pixel.Fallback{strength:1f64,error:e},
    };
    let prefix=pixel.Step{..tableStep,fallback:Some(next)};
    let tail=source.fold(fn(stack)=>stack.steps,fn(e)=>[]);
    return Ok(Stack{..s,steps:[prefix].concat(tail)});
}
pub fn stack(raw:json.Json)->Result<Stack,String> {return stackFrom(raw,resources().paint);}
pub fn stackFrom(raw:json.Json,paint:read.Palette)->Result<Stack,String> {
    let chain=recipe.layers(raw)?;
    var previous:Result<Stack,String>=Err("Missing color stack");
    for doc in chain {
        var rows:Result<List<pixel.Step>,String>=Ok([]);
        for item in doc.steps {
            let fields=v.fields(item);
            let rawStep=operation(option(fields,"type",""),fields,paint);
            rows=match rows {Ok(s)=>append(s,fields,rawStep),Err(e)=>Err(e),};
        }
        previous=match rows {
            Err(e)=>Err(e),
            Ok(steps)=>if doc.source==None {Ok(Stack{steps:steps,amount:doc.amount})}
                else {fallback(Stack{steps:steps,amount:doc.amount},previous)},
        };
    }
    return previous;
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
