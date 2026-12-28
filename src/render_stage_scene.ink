module Studio.RenderStageScene;

import "std:json" as json;
import "pixel_values.ink" as v;
import "surface_look.ink" as read;
import "render_look_inputs.ink" as inputs;
import "render_look_templates.ink" as templates;
import "render_shadow_art.ink" as art;
import "render_spatial_grade.ink" as spatial;
import "render_stage_driver.ink" as driver;
import "render_stage_settings.ink" as settings;

// Scene renderStages before optional driver expansion. A resolved asset
// can bind multiple rules to the same input row. The standalone scene
// path below uses a single neutral row, preserving explicit stack amounts.
fn clause(row:json.Member)->art.Clause {
    let name=v.text(row.value);
    if name!="" {return art.text(row.key,name);}
    return art.id(row.key,v.number(row.value));
}
fn selector(raw:json.Json)->art.Rule {
    return art.Rule{fields:v.fields(raw).map(fn(row)=>clause(row))};
}
pub fn bind(raw:json.Json,binding:u32)->Result<driver.Entry,String> {
    let m=v.fields(raw);
    if !v.only(m,["stage","stack","palette","mask","order","weight","assetId","select"]) ||
        v.has(m,"palette")==v.has(m,"stack") {return Err("Expected one render-stage stack or palette");}
    let layout=templates.Layout{..templates.empty(),stack:json.lookup(m,"stack"),palette:json.lookup(m,"palette"),
        mask:json.lookup(m,"mask")};
    let kind=v.text(v.get(m,"stage"));
    let target:Option<art.Rule>=if v.has(m,"select") {Some(selector(v.get(m,"select")))} else {None};
    return Ok(driver.Entry{..driver.entry(kind,binding,layout),selector:target,
        order:read.value(m,"order",0f64),weight:read.value(m,"weight",1f64)});
}
fn append(previous:List<driver.Entry>,raw:json.Json)->Result<List<driver.Entry>,String> {
    let next=bind(raw,0)?;
    return Ok(previous.concat([next]));
}
pub fn entries(raw:json.Json)->Result<List<driver.Entry>,String> {
    if raw==json.boolean(false) {return Ok([]);}
    let values=json.elements(raw).map_err(fn(e)=>"Expected a stage list")?;
    if length(values)>64 {return Err("Too many scene stages");}
    var out:Result<List<driver.Entry>,String>=Ok([]);
    for item in values {out=out.fold(fn(previous)=>append(previous,item),fn(e)=>Err(e));}
    return out;
}
fn neutral()->inputs.Session {
    let snapshot=inputs.Snapshot{time:0f64,samples:[]};
    return inputs.Session{snapshot:snapshot,rows:[inputs.ResultRow{strength:1f64,params:[],controlled:false}]};
}
pub fn prepare(raw:json.Json,assets:settings.Resources,grade:Option<spatial.Grade>)->Result<driver.Plan,String> {
    let rows=entries(raw)?;
    return driver.prepareWith(rows,neutral(),grade,assets);
}

// Surface aliases resolve against the scene palette, including shadow,
// midtone and highlight suffixes. Keep the surface's original owner slot
// even when it declares no local stages.
pub fn surface(raw:json.Json,assets:settings.Resources,grade:Option<spatial.Grade>)->Result<driver.Plan,String> {
    let m=v.fields(raw);
    let settingsDoc=json.lookup(m,"renderStages").fold(fn(value)=>value,fn(unit)=>json.boolean(false));
    if settingsDoc==json.boolean(false) {return driver.prepareWith([],neutral(),grade,assets);}
    let paint=read.bindRoles(raw,assets.paint.colors,json.object(assets.paint.roles))?;
    let rows=entries(settingsDoc)?;
    return driver.prepareWith(rows,neutral(),grade,settings.Resources{..assets,paint:paint});
}
