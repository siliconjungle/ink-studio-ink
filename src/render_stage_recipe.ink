module Studio.RenderStageRecipe;

import "std:json" as json;
import "render_field_query.ink" as query;
import "render_stage_colors.ink" as colors;
import "surface_look.ink" as read;
import "pixel_values.ink" as v;

// color-stack.js validateStack. Validate even a fallback that the
// present scene never reads. Compile the stack chain from the editable
// source outward, with at most eight LUTs and a single source plan.
record Recipe {steps:List<json.Json>,amount:f64,source:Option<json.Json>,}
fn unit(x:f64)->Bool {return x>=0f64 && x<=1f64;}
fn allowed(name:String)->List<String> {
    if name=="curves" {return ["curves"];}
    if name=="paletteRemap" {return ["remap"];}
    if name=="lut" {return ["lut"];}
    if name=="exposure" {return ["stops"];}
    if name=="contrast" {return ["factor","pivot"];}
    if name=="saturation" {return ["factor"];}
    if name=="hue" {return ["degrees"];}
    if name=="channelMix" {return ["matrix","offset"];}
    if name=="oklabChroma" {return ["correction","maxShift"];}
    if name=="swatchReplace" {return ["replacements"];}
    return [];
}
fn validAmount(m:List<json.Member>)->Bool {
    let enabled=v.get(m,"enabled");
    return unit(read.value(m,"amount",1f64)) &&
        (!v.has(m,"enabled") || enabled==json.boolean(true) || enabled==json.boolean(false));
}
fn step(m:List<json.Member>)->Bool {
    let extra=allowed(v.text(v.get(m,"type")));
    return length(extra)>0 && v.only(m,["type","id","amount","enabled","color"].concat(extra)) && validAmount(m);
}
fn shapes(items:List<json.Json>)->Bool {
    var ids:List<String>=[];
    var ok:Bool=true;
    for item in items {
        let m=v.fields(item);
        ok=ok && step(m);
        if v.has(m,"id") {
            let id=v.text(v.get(m,"id"));
            ok=ok && query.named(id) && !foldl(ids,false,fn(prior)=>fn(hit)=>hit || prior==id);
            ids=ids.concat([id]);
        }
    }
    return ok;
}
fn errorMetric(value:f64)->Bool {return value>=0f64 && is_finite(value);}
fn metrics(spec:json.Json)->Bool {
    let m=v.fields(spec);
    let mode=v.text(v.get(m,"mode"));
    return (mode=="exact" || mode=="sampled") && errorMetric(v.number(v.get(m,"maxChannelError"))) &&
        errorMetric(v.number(v.get(m,"rmse")));
}
fn source(baked:json.Json,items:List<json.Json>)->Result<Option<json.Json>,String> {
    let fields=v.fields(baked);
    let only=v.fields(items.at_or(0,json.null()));
    if !v.only(fields,["source","error"]) || !metrics(v.get(fields,"error")) || length(items)!=1 ||
        v.get(only,"type")!=json.text("lut") || v.get(only,"enabled")==json.boolean(false) ||
        read.value(only,"amount",1f64)!=1f64 {
        return Err("Baked RGB stacks require one active LUT and finite approximation errors");
    }
    let raw=v.get(fields,"source");
    if !colors.object(raw) {return Err("Missing editable source for a baked stack");}
    return Ok(Some(raw));
}
fn readOne(raw:json.Json)->Result<Recipe,String> {
    let m=v.fields(raw);
    let amount=read.value(m,"amount",1f64);
    if !unit(amount) || !v.only(m,["name","steps","amount","baked"]) || !query.named(v.text(v.get(m,"name"))) {
        return Err("Expected a named display stack with a unit amount");
    }
    let rows=json.elements(v.get(m,"steps")).map_err(fn(e)=>"Expected a step list")?;
    if length(rows)>64 || !shapes(rows) {return Err("Expected up to 64 valid color operations with distinct IDs");}
    if !v.has(m,"baked") {return Ok(Recipe{steps:rows,amount:amount,source:None});}
    let next=source(v.get(m,"baked"),rows)?;
    return Ok(Recipe{steps:rows,amount:amount,source:next});
}
pub fn layers(raw:json.Json)->Result<List<Recipe>,String> {
    var rows:List<Recipe>=[];
    var next:Option<json.Json>=Some(raw);
    var problem:String="";
    for depth in 0..9 {
        if next!=None {
            let parsed=readOne(next.fold(fn(value)=>value,fn(unit)=>json.null()));
            next=match parsed {Ok(r)=>r.source,Err(e)=>None,};
            rows=match parsed {Ok(r)=>[r].concat(rows),Err(e)=>rows,};
            problem=match parsed {Ok(r)=>"",Err(e)=>e,};
        }
    }
    if problem!="" {return Err(problem);}
    if next!=None {return Err("At most eight baked tables may wrap a source");}
    return Ok(rows);
}
