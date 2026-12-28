module Studio.RenderStageOptics;

import "std:json" as json;
import "pixel_values.ink" as v;
import "render_color_stages.ink" as c;
import "render_stage_settings.ink" as settings;
import "render_stage_scene.ink" as scene;
import "render_stage_driver.ink" as driver;
import "render_stage_select.ink" as selectStage;
import "render_shadow_art.ink" as art;
import "render_look_inputs.ink" as inputs;
import "render_look_templates.ink" as templates;
import "surface_look.ink" as read;

// render-stages.js optics. Expand a dual entry adjacent stack first,
// palette second. The stable order sort is shared with animated looks.
fn palette(raw:json.Json)->json.Json {
    let array=json.elements(raw).fold(fn(values)=>true,fn(e)=>false);
    if array {return json.object([json.Member{key:"palette",value:raw}]);}
    return raw;
}
fn rule(m:List<json.Member>,binding:u32,stage:String,layout:templates.Layout)->driver.Entry {
    let selector=scene.selector(v.get(m,"select"));
    return driver.Entry{..driver.entry(stage,binding,layout),selector:Some(selector),
        order:read.value(m,"order",0f64),weight:read.value(m,"weight",1f64)};
}
pub fn bind(raw:json.Json,binding:u32)->Result<List<driver.Entry>,String> {
    let m=v.fields(raw);
    if !v.only(m,["stack","palette","select","weight","order","assetId"]) ||
        !v.has(m,"select") || (!v.has(m,"stack") && !v.has(m,"palette")) {
        return Err("Optical rules need a selector and a stack or palette");
    }
    var out:List<driver.Entry>=[];
    if v.has(m,"stack") {
        let lay=templates.Layout{..templates.empty(),stack:json.lookup(m,"stack")};
        out=[rule(m,binding,"lit",lay)];
    }
    if v.has(m,"palette") {
        let lay=templates.Layout{..templates.empty(),palette:Some(palette(v.get(m,"palette")))};
        out=out.concat([rule(m,binding,"palette",lay)]);
    }
    return Ok(out);
}
fn append(rows:List<driver.Entry>,raw:json.Json)->Result<List<driver.Entry>,String> {
    let pair=bind(raw,0)?;
    return Ok(rows.concat(pair));
}
pub fn entries(raw:json.Json)->Result<List<driver.Entry>,String> {
    if raw==json.boolean(false) {return Ok([]);}
    let values=json.elements(raw).map_err(fn(e)=>"Expected a list of optical entries")?;
    if length(values)>32 {return Err("Expected up to 32 optical looks");}
    var out:Result<List<driver.Entry>,String>=Ok([]);
    for item in values {out=match out {Ok(rows)=>append(rows,item),Err(e)=>Err(e),};}
    return out;
}
pub fn prepare(raw:json.Json,assets:settings.Resources)->Result<driver.Optics,String> {
    let rows=entries(raw)?;
    return driver.opticalRows(rows,scene.neutral(),assets);
}
pub fn empty()->driver.Optics {
    return driver.Optics{plan:driver.Plan{layers:[],book:driver.tables([],true)},indices:[]};
}
record Media {water:String,reflection:String,}
pub fn names(water:String,reflection:String)->Media {return Media{water:water,reflection:reflection};}
fn selection(a:driver.Layer,scope:selectStage.Name,base:u32)->Option<c.Active> {
    if !driver.applies(a,scope) {return None;}
    return Some(c.Active{..a.rule.stack,id:a.rule.stack.id+base});
}
fn matching(o:driver.Optics,id:String,kind:String,base:u32)->List<c.Active> {
    let scope=selectStage.Name{target:art.target(),medium:selectStage.Medium{name:id,kind:kind}};
    let rows=o.plan.layers.map(fn(a)=>selection(a,scope,base));
    var matched:Buffer<c.Active>=Buffer.empty();
    for i in o.indices {
        matched=match rows.at_or(i,None) {None=>matched,Some(row)=>matched.push(row),};
    }
    return matched.freeze();
}
record Slots {water:List<c.Active>,reflection:List<c.Active>,}
pub fn slots(o:driver.Optics,media:Media,base:u32,upload:c.Upload)->Slots {
    if !upload.optics || upload.stage!="" || length(o.indices)==0 {return Slots{water:[],reflection:[]};}
    let water:List<c.Active>=if upload.pool.wet {matching(o,media.water,"water",base)} else {[]};
    let reflection:List<c.Active>=if media.reflection!="" {matching(o,media.reflection,"reflection",base)} else {[]};
    return Slots{water:water,reflection:reflection};
}
