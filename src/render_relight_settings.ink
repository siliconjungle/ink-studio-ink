module Studio.RenderRelightSettings;

import "std:json" as j;
import "pixel_values.ink" as v;
import "portauthor_document.ink" as d;
import "surface_look.ink" as look;
import "surface_palette.ink" as color;
import "render_shadow_art.ink" as art;
import "lighting_targets.ink" as light;
import "geometry_math.ink" as g;
import "js_math.ink" as math;
import "rig.ink" as r;

// splat-relighting.js. The authored sun and ambient remain the reference
// even when the live settings replace them or delete a named lamp.
record Sun {direction:r.Point,color:r.Point,intensity:f64,}
enum Source {Disabled,Environment,Directional(Sun),}
record Lamp {at:r.Point,reach:f64,reach2:f64,color:r.Point,intensity:f64,select:Option<art.Rule>,}
record Settings {
    ambient:f64,sun:Source,referenceAmbient:f64,referenceSun:Source,referenceTime:f64,
    strength:f64,lamps:List<Lamp>,select:Option<art.Rule>,
}
fn white()->r.Point {return r.point(1f64,1f64,1f64);}
fn tint(m:List<j.Member>)->Result<r.Point,String> {
    if !v.has(m,"color") {return Ok(white());}
    return match color.literal(v.text(v.get(m,"color"))) {
        Some(rgb)=>Ok(light.tint(rgb)),
        None=>Err("A relight color needs #rrggbb"),
    };
}
fn select(m:List<j.Member>)->Result<Option<art.Rule>,String> {
    if !v.has(m,"select") {return Ok(None);}
    let q=art.selector(v.get(m,"select"));
    if !art.targetRule(q,true) {return Err("Invalid relight selector");}
    return Ok(Some(q));
}
fn power(m:List<j.Member>)->Result<f64,String> {
    let intensity=look.value(m,"intensity",1f64);
    if !light.range(intensity,0f64,8f64) {return Err("Light intensity must be in 0..8");}
    return Ok(intensity);
}
fn directional(raw:j.Json)->Result<Source,String> {
    if raw==j.boolean(false) {return Ok(Source.Disabled);}
    if raw==j.text("environment") {return Ok(Source.Environment);}
    let m=v.fields(raw);
    if !d.object(raw) || !v.only(m,["direction","color","intensity"]) {return Err("Invalid relight sun settings");}
    let axis=look.vector(v.get(m,"direction"));
    let len=math.hypot_all([axis.x,axis.y,axis.z]);
    if !is_finite(len) || len<=1e-8f64 {return Err("A relight sun needs a nonzero XYZ direction");}
    let rgb=tint(m)?;
    let intensity=power(m)?;
    return Ok(Source.Directional(Sun{direction:g.divide(axis,len),color:rgb,intensity:intensity}));
}
fn point(raw:j.Json)->Result<Option<Lamp>,String> {
    let m=v.fields(raw);
    if !d.object(raw) || !v.only(m,["at","range","color","intensity","enabled","select"]) {return Err("Invalid point light settings");}
    let position=look.vector(v.get(m,"at"));
    let enabled=j.lookup(m,"enabled").fold(fn(q)=>q,fn(none)=>j.boolean(true));
    if !is_finite(position.x) || !is_finite(position.y) || !is_finite(position.z) ||
        (enabled!=j.boolean(true) && enabled!=j.boolean(false)) {return Err("A point light needs XYZ and a boolean enabled flag");}
    let reach=look.value(m,"range",4f64);
    if !light.range(reach,0.001f64,1024f64) {return Err("Point light range must be in 0.001..1024");}
    let rgb=tint(m)?;
    let intensity=power(m)?;
    let target=select(m)?;
    if enabled==j.boolean(false) || intensity==0f64 {return Ok(None);}
    return Ok(Some(Lamp{at:position,reach:reach,reach2:light.reach2(reach),color:rgb,intensity:intensity,select:target}));
}
fn definition(raw:Option<j.Json>)->Result<j.Json,String> {
    let item=raw.fold(fn(a)=>a,fn(unit)=>j.boolean(false));
    if item==j.boolean(true) || item==j.boolean(false) {return Ok(j.object([]));}
    if !d.object(item) || !v.only(v.fields(item),["ambient","sun","referenceTime","strength","lights","select"]) {
        return Err("Invalid splat relighting settings");
    }
    if d.has(item,"lights") && !d.object(d.get(item,"lights")) {return Err("Relight lights need a table of named lights");}
    return Ok(item);
}
fn edit(previous:Result<j.Json,String>,delta:j.Member)->Result<j.Json,String> {
    let table=previous?;
    if delta.value==j.null() {return Ok(j.object(v.fields(table).filter(fn(e)=>e.key!=delta.key)));}
    if !d.object(delta.value) {return Err("Point light edits need a settings object or null");}
    let merged=d.overlay(d.get(table,delta.key),v.fields(delta.value));
    return Ok(d.overlay(table,[d.member(delta.key,merged)]));
}
fn add(previous:Result<List<Lamp>,String>,entry:j.Member)->Result<List<Lamp>,String> {
    let lamps=previous?;
    if !art.named(entry.key) {return Err("A point light needs a name");}
    let item=point(entry.value)?;
    return Ok(item.fold(fn(a)=>lamps.concat([a]),fn(unit)=>lamps));
}
fn lamps(base:j.Json,update:j.Json)->Result<List<Lamp>,String> {
    var table:Result<j.Json,String>=Ok(d.get(base,"lights"));
    for delta in v.fields(d.get(update,"lights")) {table=edit(table,delta);}
    let merged=table?;
    let entries=v.fields(merged);
    if length(entries)>32 {return Err("A relight rig supports up to 32 point lights");}
    var selected:Result<List<Lamp>,String>=Ok([]);
    for entry in entries {selected=add(selected,entry);}
    return selected;
}
fn source(m:List<j.Member>,reference:Bool)->Result<Source,String> {
    if !v.has(m,"sun") || (reference && v.get(m,"sun")==j.null()) {return Ok(Source.Environment);}
    return directional(v.get(m,"sun"));
}
fn merge(base:j.Json,update:j.Json)->Result<Settings,String> {
    let lights=lamps(base,update)?;
    let m=v.fields(d.overlay(base,v.fields(update)));
    let old=v.fields(base);
    let sunlight=source(m,false)?;
    let earlier=source(old,true)?;
    let selector=select(m)?;
    let ambient=look.value(m,"ambient",0.45f64);
    let baked=if v.get(old,"ambient")==j.null() {0.45f64} else {v.number(v.get(old,"ambient"))};
    let time=look.value(m,"referenceTime",0f64);
    let weight=look.value(m,"strength",1f64);
    if !light.range(ambient,0.02f64,4f64) || !light.range(baked,0.02f64,4f64) {return Err("Relight ambient must be in 0.02..4");}
    if !light.range(time,-1e9f64,1e9f64) || !light.range(weight,0f64,1f64) {return Err("Invalid relight time or strength");}
    return Ok(Settings{ambient:ambient,sun:sunlight,referenceAmbient:baked,referenceSun:earlier,
        referenceTime:time,strength:weight,lamps:lights,select:selector});
}
// KIT.splatRelighting.settings
pub fn settings(authored:Option<j.Json>,override:Option<j.Json>)->Result<Option<Settings>,String> {
    if override==Some(j.boolean(false)) || (override==None && (authored==None || authored==Some(j.boolean(false)))) {
        return Ok(None);
    }
    let base=definition(authored)?;
    let update=definition(override)?;
    let config=merge(base,update)?;
    return Ok(Some(config));
}
