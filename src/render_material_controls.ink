module Studio.RenderMaterialControls;

import "std:json" as j;
import "pixel_values.ink" as v;
import "portauthor_document.ink" as doc;
import "surface_palette.ink" as swatch;
import "render_field_query.ink" as query;
import "lighting_materials.ink" as light;

// material-controls.js. Preserve authored scalar roughness as a scalar in a
// portable descriptor, even though the lobe always consumes two directions.
record Grain {along:f64,across:f64,paired:Bool,}
record Coating {weight:f64,roughness:f64,ior:f64,color:List<f64>,}
record Controls {
    roughness:Grain,metalness:f64,ior:f64,transmission:f64,thickness:f64,absorption:f64,
    color:Option<List<f64>>,coating:Coating,
}

fn members(raw:j.Json,keys:List<String>)->Result<List<j.Member>,String> {
    if !doc.object(raw) {return Err("Material settings must be an object");}
    let m=v.fields(raw);
    if !v.only(m,keys) {return Err("Unknown material control");}
    return Ok(m);
}
fn controls(raw:j.Json)->Result<List<j.Member>,String> {
    return members(raw,["roughness","metalness","ior","transmission","thickness","absorption","color","coating"]);
}
fn amount(m:List<j.Member>,key:String,defaultValue:f64,nullable:Bool)->f64 {
    if !v.has(m,key) {return defaultValue;}
    let x=v.get(m,key);
    return if nullable && x==j.null() {defaultValue} else {v.number(x)};
}
fn unit(x:f64)->Bool {return light.valid(x,0f64,1f64);}
fn white()->List<f64> {return [1f64,1f64,1f64];}
fn triple(raw:j.Json,limit:f64)->Result<List<f64>,String> {
    let a=v.items(raw);
    if length(a)!=3 {return Err("A material color needs three channels");}
    let channels=a.map(fn(x)=>v.number(x));
    if length(channels.filter(fn(x)=>!light.valid(x,0f64,limit)))>0 {return Err("Material color channel out of range");}
    return Ok(if limit==1f64 {channels} else {channels.map(fn(x)=>light.channel(x))});
}
fn color(raw:j.Json)->Result<List<f64>,String> {
    let literal=swatch.literal(v.text(raw));
    return match literal {
        Some(word)=>Ok(light.pigment(word,false)),
        None=>triple(raw,1f64),
    };
}
fn optional(m:List<j.Member>,key:String)->Result<Option<List<f64>>,String> {
    if !v.has(m,key) {return Ok(None);}
    let c=color(v.get(m,key))?;
    return Ok(Some(c));
}
fn grain(m:List<j.Member>)->Result<Grain,String> {
    let n=amount(m,"roughness",0.45f64,false);
    if unit(n) {return Ok(Grain{along:n,across:n,paired:false});}
    let a=v.items(v.get(m,"roughness"));
    let along=v.number(a.at_or(0,j.null()));
    let across=v.number(a.at_or(1,j.null()));
    if length(a)!=2 || !unit(along) || !unit(across) {return Err("Roughness needs a unit scalar or along/across pair");}
    return Ok(Grain{along:along,across:across,paired:true});
}
fn simple(weight:f64)->Coating {
    return Coating{weight:weight,roughness:0.12f64,ior:1.5f64,color:white()};
}
fn coating(m:List<j.Member>)->Result<Coating,String> {
    let raw=v.get(m,"coating");
    if !v.has(m,"coating") || raw==j.boolean(false) {return Ok(simple(0f64));}
    let n=v.number(raw);
    if unit(n) {return Ok(simple(n));}
    let c=members(raw,["weight","roughness","ior","color"])?;
    let weight=amount(c,"weight",1f64,true);
    let roughness=amount(c,"roughness",0.12f64,true);
    let ior=amount(c,"ior",1.5f64,true);
    if !unit(weight) || !unit(roughness) || !light.valid(ior,1f64,4f64) {return Err("Invalid coating controls");}
    let paint=v.get(c,"color");
    let rgb=color(if paint==j.null() {j.text("#ffffff")} else {paint})?;
    return Ok(Coating{weight:weight,roughness:roughness,ior:ior,color:rgb});
}
fn valid(c:Controls)->Bool {
    return unit(c.metalness) && light.valid(c.ior,1f64,4f64) && unit(c.transmission) &&
        light.valid(c.thickness,0.0001f64,1024f64) && light.valid(c.absorption,0f64,32f64);
}
// KIT.material.describe
pub fn describe(raw:j.Json)->Result<Controls,String> {
    let m=controls(raw)?;
    let width=grain(m)?;
    let rgb=optional(m,"color")?;
    let coat=coating(m)?;
    let c=Controls{roughness:width,metalness:amount(m,"metalness",0f64,false),
        ior:amount(m,"ior",1.5f64,false),transmission:amount(m,"transmission",0f64,false),
        thickness:amount(m,"thickness",0.1f64,false),absorption:amount(m,"absorption",0f64,false),
        color:rgb,coating:coat};
    if !valid(c) {return Err("Material setting out of range");}
    return Ok(c);
}

fn numbers(a:List<f64>)->j.Json {return j.array(a.map(fn(n)=>query.scalar(n)));}
fn numeric(key:String,n:f64)->j.Member {return doc.member(key,query.scalar(n));}
fn vector(key:String,a:List<f64>)->j.Member {return doc.member(key,numbers(a));}
fn coatData(c:Coating)->j.Json {
    return j.object([numeric("weight",c.weight),numeric("roughness",c.roughness),numeric("ior",c.ior),vector("color",c.color)]);
}
fn widthData(x:Grain)->j.Json {
    return if x.paired {numbers([x.along,x.across])} else {query.scalar(x.along)};
}
fn paint(key:String,rgb:Option<List<f64>>)->List<j.Member> {
    return rgb.fold(fn(tint)=>[vector(key,tint)],fn(none)=>[]);
}
pub fn descriptor(c:Controls)->j.Json {
    let rows=[doc.member("roughness",widthData(c.roughness)),numeric("metalness",c.metalness),
        numeric("ior",c.ior),numeric("transmission",c.transmission),numeric("thickness",c.thickness),
        numeric("absorption",c.absorption)];
    return j.object(rows.concat(paint("color",c.color)).concat([doc.member("coating",coatData(c.coating))]));
}
// KIT.material.apply
pub fn apply(base:j.Json,raw:j.Json)->Result<j.Json,String> {
    let ramp=j.elements(base).fold(fn(rows)=>true,fn(issue)=>false);
    if !ramp && !doc.object(base) {return Err("A controlled material needs a base material or ramp");}
    let c=describe(raw)?;
    let material=if ramp {j.object([doc.member("r",base)])} else {base};
    return Ok(doc.overlay(material,[doc.member("controls",descriptor(c))]));
}
