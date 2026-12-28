module Studio.RenderStageColors;

import "std:json" as json;
import "pixel_values.ink" as v;
import "render_color_stages.ink" as c;
import "render_stage_space.ink" as space;
import "surface_look.ink" as read;

// color-space.js descriptor and settings. Reject explicit null, unknown
// options and incomplete channel bounds while retaining absent defaults.
fn object(x:json.Json)->Bool {return json.members(x).fold(fn(m)=>true,fn(e)=>false);}
fn name(m:List<json.Member>,field:String,defaultValue:String)->String {
    return json.lookup(m,field).fold(fn(raw)=>v.text(raw),fn(unit)=>defaultValue);
}
fn rgb(raw:json.Json)->c.RGB {
    let p=read.vector(raw);
    return c.rgb(p.x,p.y,p.z);
}
fn triple(n:f64)->c.RGB {return c.rgb(n,n,n);}
fn bounded(base:space.Profile,raw:json.Json)->space.Profile {
    let row=v.items(raw);
    if length(row)==2 {
        return space.Profile{..base,lo:triple(v.number(row.at_or(0,json.null()))),hi:triple(v.number(row.at_or(1,json.null())))};
    }
    let m=v.fields(raw);
    if !v.only(m,["min","max"]) {return space.Profile{..base,lo:space.invalid()};}
    return space.Profile{..base,lo:rgb(v.get(m,"min")),hi:rgb(v.get(m,"max"))};
}
pub fn descriptor(raw:json.Json)->Result<space.Profile,String> {
    let m=v.fields(raw);
    let profile=if object(raw) {name(m,"space","srgb")} else {v.text(raw)};
    let p3=profile=="display-p3" || profile=="display-p3-linear";
    let linear=profile=="srgb-linear" || profile=="display-p3-linear";
    if (!p3 && !linear && profile!="srgb") || !v.only(m,["space","outOfRange","range"]) {
        return Err("Expected sRGB or display P3 with an optional linear transfer");
    }
    let base=space.Profile{..space.working(),linear:linear,p3:p3,policy:name(m,"outOfRange","preserve")};
    let result=json.lookup(m,"range").fold(fn(value)=>bounded(base,value),fn(unit)=>base);
    if !space.valid(result) {return Err("Invalid color spaces, ranges or out-of-range policy");}
    return Ok(result);
}
fn readProfile(m:List<json.Member>,key:String)->Result<space.Profile,String> {
    if !v.has(m,key) {return Ok(space.working());}
    return descriptor(v.get(m,key));
}
pub fn settings(raw:json.Json)->Result<space.Contract,String> {
    let m=v.fields(raw);
    if !object(raw) || !v.only(m,["input","output"]) {return Err("Expected an input and output color contract");}
    let input=readProfile(m,"input")?;
    let output=readProfile(m,"output")?;
    return Ok(space.Contract{input:input,output:output});
}
fn option(m:List<json.Member>)->Result<Option<space.Contract>,String> {
    if !v.has(m,"color") {return Ok(None);}
    let contract=settings(v.get(m,"color"))?;
    return Ok(Some(contract));
}
