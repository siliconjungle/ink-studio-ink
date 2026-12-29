module Studio.ShadePbr;

import "std:json" as j;
import "pixel_values.ink" as v;
import "portauthor_document.ink" as doc;
import "portauthor_references.ink" as refs;
import "portcolor_core.ink" as color;
import "portcolor_pbr.ink" as packed;
import "lighting_materials.ink" as lighting;
import "render_material_controls.ink" as controls;
import "surface_look.ink" as surfaceLook;
import "render_shadow_art.ink" as art;
import "render_stage_select.ink" as targets;
import "shade_keys.ink" as keys;
import "shade_pbr_ramps.ink" as ramps;
import "geometry_math.ink" as geom;
import "rig.ink" as r;

// PBR materials are addressed by one-based IDs, with 0 denoting an
// unbound surface. Colors are linear in a plan, except for the authored
// lighting ramps which interpolate in display space.
record Options {
    palette:List<u32>,paletteRoles:j.Json,surfaceLightRamps:Option<j.Json>,
    specularSampling:Option<Bool>,paintShadowBands:Bool,
}
record Material {values:packed.Material,ramps:ramps.Ramps,wrap:f64,rampStrength:f64,}
record Light {
    direction:r.Point,color:r.Point,rampIntensity:f64,shadows:Bool,mapSize:u32,bias:f64,filter:u32,
}
record Environment {sky:r.Point,horizon:r.Point,ground:r.Point,intensity:f64,}
record Binding {select:art.Rule,id:u32,}
record Plan {
    names:List<String>,materials:List<Material>,bindings:List<Binding>,defaultId:u32,lights:List<Light>,
    environment:Environment,exposure:f64,projections:List<packed.Projection>,specularSampling:Bool,hasBands:Bool,
}
record Finish {roughness:Option<f64>,metalness:Option<f64>,}
record Chart {objectId:art.Label,materialId:art.Label,partId:String,id:String,}
pub fn options()->Options {
    return Options{palette:[],paletteRoles:j.object([]),surfaceLightRamps:None,specularSampling:None,paintShadowBands:true};
}
fn components(p:r.Point)->List<f64> {return [p.x,p.y,p.z];}
fn point(a:List<f64>)->r.Point {return r.point(a.at_or(0,0f64),a.at_or(1,0f64),a.at_or(2,0f64));}
fn unit(p:r.Point,fallback:r.Point)->r.Point {
    let size=geom.len(p);
    return if size>1e-8f64 {geom.divide(p,size)} else {fallback};
}
fn finite(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn vector(raw:j.Json,label:String)->Result<r.Point,String> {
    let xyz=surfaceLook.vector(raw);
    if !finite(xyz) {return Err(string_concat(label," needs three finite numbers"));}
    return Ok(xyz);
}
fn fallback(fields:List<j.Member>,key:String,other:j.Json)->j.Json {
    let raw=v.get(fields,key);
    return if raw==j.null() {other} else {raw};
}
fn inRange(value:f64,label:String,low:f64,high:f64)->Result<f64,String> {
    if !color.within(value,low,high) {
        let first=doc.token(low);
        let last=doc.token(high);
        let limits=string_concat(first,string_concat(" and ",last));
        return Err(string_concat(label,string_concat(" must be between ",limits)));
    }
    return Ok(value);
}
fn number(fields:List<j.Member>,key:String,other:f64,label:String,low:f64,high:f64)->Result<f64,String> {
    let value=v.get(fields,key);
    return inRange(if value==j.null() {other} else {v.number(value)},label,low,high);
}
fn optional(fields:List<j.Member>,key:String,label:String)->Result<f64,String> {
    if !v.has(fields,key) {return Ok(-1f64);}
    return inRange(v.number(v.get(fields,key)),label,0f64,1f64);
}
fn decode(rgb:List<f64>)->List<f64> {
    var linear:Buffer<f64>=Buffer.empty();
    for value in rgb {
        let channel=color.linear(value);
        linear=linear.push(channel);
    }
    return linear.freeze();
}
fn defaultColor(fields:List<j.Member>,key:String,hex:String)->Result<r.Point,String> {
    let channels=controls.color(fallback(fields,key,j.text(hex)))?;
    return Ok(point(decode(channels)));
}
fn swatch(fields:List<j.Member>,key:String,other:List<f64>)->Result<List<f64>,String> {
    if !v.has(fields,key) {return Ok(other);}
    return controls.color(v.get(fields,key));
}
fn strength(fields:List<j.Member>)->Result<f64,String> {
    if !v.has(fields,"emission") {return Ok(1f64);}
    return number(fields,"emissionStrength",1f64,"Emission strength",0f64,64f64);
}
fn coating(value:j.Json)->Result<f64,String> {
    if j.as_number(value).fold(fn(token)=>true,fn(e)=>false) {return inRange(v.number(value),"Coating weight",0f64,1f64);}
    if value==j.null() || value==j.boolean(false) || value==j.text("") {return Ok(-1f64);}
    return number(v.fields(value),"weight",1f64,"Coating weight",0f64,1f64);
}
record Highlight {rgb:List<f64>,weight:f64,threshold:f64,}
fn highlight(raw:j.Json,hasRamp:Bool)->Result<Highlight,String> {
    let fields=v.fields(raw);
    let rgb=swatch(fields,"color",components(r.zero()))?;
    let threshold=number(fields,"threshold",0.25f64,"Highlight threshold",0f64,64f64)?;
    let strength=if hasRamp || v.has(fields,"color") {fallback(fields,"strength",j.number("1"))} else {j.number("0")};
    let weight=inRange(v.number(strength),"Highlight strength",0f64,1f64)?;
    return Ok(Highlight{rgb:rgb,weight:weight,threshold:threshold});
}
fn baseMaterial(fields:List<j.Member>,ior:f64,highlightRamp:Bool)->Result<packed.Material,String> {
    let base=swatch(fields,"baseColor",[])?;
    let roughness=optional(fields,"roughness","Roughness")?;
    let metalness=optional(fields,"metalness","Metalness")?;
    let anisotropy=number(fields,"anisotropy",0f64,"Anisotropy",-0.9f64,0.9f64)?;
    let coat=coating(v.get(fields,"coating"))?;
    let coatRough=number(v.fields(v.get(fields,"coating")),"roughness",0.18f64,"Coating roughness",0f64,1f64)?;
    let glow=swatch(fields,"emission",components(r.zero()))?;
    let accent=highlight(v.get(fields,"highlight"),highlightRamp)?;
    return Ok(packed.Material{base:base,roughness:roughness,metalness:metalness,f0:lighting.dielectric(ior),
        anisotropy:anisotropy,emission:glow,coat:coat,highlight:accent.rgb,threshold:accent.threshold,
        coatRoughness:coatRough,highlightWeight:accent.weight});
}
record Authored {material:Material,gain:f64,}
fn material(row:j.Member,override:j.Json,config:Options)->Result<Authored,String> {
    if !doc.object(row.value) {return Err("PBR material needs an object");}
    let fields=v.fields(row.value);
    let ior=number(fields,"ior",1.5f64,"Material IOR",1f64,4f64)?;
    let palette=surfaceLook.bindRoles(row.value,config.palette,config.paletteRoles)?;
    let transfer=ramps.prepare(row.value,doc.get(override,row.key),palette,config.paintShadowBands)?;
    let values=baseMaterial(fields,ior,transfer.highlight!=None)?;
    let wrap=number(fields,"wrap",0f64,"PBR diffuse ramp wrap",0f64,1f64)?;
    let opacity=number(fields,"rampStrength",1f64,"PBR diffuse ramp strength",0f64,1f64)?;
    let gain=strength(fields)?;
    return Ok(Authored{material:Material{values:values,ramps:transfer,wrap:wrap,rampStrength:opacity},gain:gain});
}
// Decode each optional swatch exactly once, after validation. The operator
// gain applies to emitted radiance in linear space, never to encoded RGB.
fn linearMaterial(authored:Authored)->Material {
    let source=authored.material.values;
    let glow=decode(source.emission).map(fn(x)=>x*authored.gain);
    let values=packed.Material{..source,base:decode(source.base),emission:glow,highlight:decode(source.highlight)};
    return Material{..authored.material,values:values};
}
fn collectMaterials(entries:List<j.Member>,override:j.Json,config:Options)->Result<List<Material>,String> {
    var result:Buffer<Material>=Buffer.empty();
    var error:String="";
    for row in entries {
        if error=="" {
            let item=material(row,override,config);
            error=item.fold(fn(value)=>"",fn(e)=>e);
            result=match item {Ok(value)=>result.push(linearMaterial(value)),Err(e)=>result,};
        }
    }
    if error!="" {return Err(error);}
    return Ok(result.freeze());
}
fn id(names:List<String>,raw:j.Json)->Result<u32,String> {
    let key=v.text(raw);
    let i=refs.slot(names,key);
    if i>=length(names) || !j.as_text(raw).fold(fn(text)=>true,fn(e)=>false) {
        return Err(string_concat("Unknown PBR material: ",key));
    }
    return Ok(i+1);
}
fn assigned(names:List<String>,fields:List<j.Member>,key:String)->Result<u32,String> {
    if !v.has(fields,key) {return Ok(0);}
    return id(names,v.get(fields,key));
}
fn bounded(raw:j.Json,max:u32,label:String)->Result<List<j.Json>,String> {
    if raw==j.null() {return Ok([]);}
    let items=v.items(raw);
    if length(items)>max || !j.elements(raw).fold(fn(a)=>true,fn(e)=>false) {
        return Err(string_concat(label,string_concat(" supports up to ",string_concat(doc.token(f64_from_u32(max))," entries"))));
    }
    return Ok(items);
}
fn binding(names:List<String>,raw:j.Json)->Result<Binding,String> {
    let selector=art.selector(doc.get(raw,"select"));
    if !art.targetRule(selector,true) {return Err("Invalid PBR target selector");}
    let slot=id(names,doc.get(raw,"material"))?;
    return Ok(Binding{select:selector,id:slot});
}
fn bindings(names:List<String>,raw:j.Json)->Result<List<Binding>,String> {
    let entries=bounded(raw,4096,"PBR bindings")?;
    var output:Buffer<Binding>=Buffer.empty();
    var issue:String="";
    for entry in entries {
        if issue=="" {
            let item=binding(names,entry);
            issue=item.fold(fn(value)=>"",fn(e)=>e);
            output=item.fold(fn(value)=>output.push(value),fn(e)=>output);
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(output.freeze());
}

fn light(raw:j.Json)->Result<Light,String> {
    let fields=v.fields(raw);
    let axis=vector(v.get(fields,"direction"),"Light direction")?;
    let direction=unit(axis,r.zero());
    if direction==r.zero() {return Err("Light direction must be nonzero");}
    let intensity=number(fields,"intensity",1f64,"Light intensity",0f64,64f64)?;
    let rgb=defaultColor(fields,"color","#ffffff")?;
    let tint=r.scale(rgb,intensity);
    let enabled=v.get(fields,"shadows");
    let size=if v.has(fields,"mapSize") {v.word(v.get(fields,"mapSize"),1024)} else {256};
    let filter=if v.has(fields,"filter") {v.word(v.get(fields,"filter"),2)} else {1};
    if (v.has(fields,"shadows") && enabled!=j.boolean(true) && enabled!=j.boolean(false)) ||
        size<32 || size>1024 || filter>2 {return Err("PBR shadows need a switch, mapSize of 32–1024 and filter of 0–2");}
    let bias=inRange(surfaceLook.value(fields,"bias",0.02f64),"PBR shadow bias",0f64,10f64)?;
    let amount=color.sat(r.max(tint.x,r.max(tint.y,tint.z)));
    return Ok(Light{direction:direction,color:tint,rampIntensity:amount,shadows:enabled==j.boolean(true) && amount>0f64,
        mapSize:size,bias:bias,filter:filter});
}
fn lights(value:j.Json,override:Option<j.Json>)->Result<List<Light>,String> {
    let raw=override.fold(fn(entry)=>if entry==j.null() {value} else {entry},fn(e)=>value);
    let entries=bounded(raw,4,"PBR lights")?;
    var output:Buffer<Light>=Buffer.empty();
    var issue:String="";
    for entry in entries {
        if issue=="" {
            let item=light(entry);
            issue=item.fold(fn(value0)=>"",fn(e)=>e);
            output=item.fold(fn(value0)=>output.push(value0),fn(e)=>output);
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(output.freeze());
}
fn environment(raw:j.Json)->Result<Environment,String> {
    let fields=v.fields(raw);
    let sky=defaultColor(fields,"sky","#a9c1ef")?;
    let horizon=defaultColor(fields,"horizon","#948e9a")?;
    let ground=defaultColor(fields,"ground","#50414f")?;
    let strength=number(fields,"intensity",0.45f64,"Environment intensity",0f64,16f64)?;
    return Ok(Environment{sky:sky,horizon:horizon,ground:ground,intensity:strength});
}
record Axes {origin:r.Point,u:r.Point,v:r.Point,normal:r.Point,}
fn axes(fields:List<j.Member>)->Result<Axes,String> {
    let origin=vector(v.get(fields,"origin"),"Projection origin")?;
    let u=vector(v.get(fields,"u"),"Projection U span")?;
    let vertical=vector(v.get(fields,"v"),"Projection V span")?;
    let normal=unit(r.cross(u,vertical),r.zero());
    if normal==r.zero() {return Err("Projection spans must enclose an area");}
    let dualU=r.cross(vertical,normal);
    let dualV=r.cross(normal,u);
    return Ok(Axes{origin:origin,normal:normal,u:geom.divide(dualU,r.dot(u,dualU)),v:geom.divide(dualV,r.dot(vertical,dualV))});
}
record Channels {base:List<f64>,roughness:f64,metalness:f64,coat:f64,emission:List<f64>,}
fn projected(channels:List<j.Member>)->Result<Channels,String> {
    let base=swatch(channels,"baseColor",[])?;
    let rough=optional(channels,"roughness","Projected roughness")?;
    let metal=optional(channels,"metalness","Projected metalness")?;
    let coat=optional(channels,"coating","Projected coating")?;
    let glow=swatch(channels,"emission",[])?;
    return Ok(Channels{base:base,roughness:rough,metalness:metal,coat:coat,emission:glow});
}
fn projection(names:List<String>,raw:j.Json)->Result<packed.Projection,String> {
    if !doc.object(raw) {return Err("PBR projection needs an object");}
    let fields=v.fields(raw);
    let slot=assigned(names,fields,"material")?;
    let a=axes(fields)?;
    let reach=number(fields,"reach",0.1f64,"Projection reach",1e-5f64,1e6f64)?;
    let feather=number(fields,"feather",0.05f64,"Projection feather",0f64,0.5f64)?;
    let weight=number(fields,"opacity",1f64,"Projection opacity",0f64,1f64)?;
    let channels=projected(v.fields(v.get(fields,"channels")))?;
    return Ok(packed.Projection{id:f64_from_u32(slot),origin:components(a.origin),u:components(a.u),v:components(a.v),
        normal:components(a.normal),reach:reach,feather:feather,weight:weight,base:channels.base,
        roughness:channels.roughness,metalness:channels.metalness,coat:channels.coat,emission:channels.emission});
}
fn linearProjection(layer:packed.Projection)->packed.Projection {
    return packed.Projection{..layer,base:decode(layer.base),emission:decode(layer.emission)};
}
fn projections(names:List<String>,raw:j.Json)->Result<List<packed.Projection>,String> {
    let entries=bounded(raw,8,"PBR projections")?;
    var output:Buffer<packed.Projection>=Buffer.empty();
    var issue:String="";
    for entry in entries {
        if issue=="" {
            let item=projection(names,entry);
            issue=item.fold(fn(value)=>"",fn(e)=>e);
            output=match item {Ok(value)=>output.push(linearProjection(value)),Err(e)=>output,};
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(output.freeze());
}
fn sampling(fields:List<j.Member>,config:Options)->Result<Bool,String> {
    if config.specularSampling!=None {return Ok(config.specularSampling.fold(fn(b)=>b,fn(e)=>false));}
    let raw=fallback(fields,"specularSampling",j.boolean(false));
    if raw!=j.boolean(true) && raw!=j.boolean(false) {return Err("PBR specularSampling needs a boolean");}
    return Ok(raw==j.boolean(true));
}
fn namedEntries(fields:List<j.Member>)->Result<List<j.Member>,String> {
    let value=v.get(fields,"materials");
    if !doc.object(value) {return Err("Named PBR materials needs an object");}
    let entries=v.fields(value);
    if length(entries)==0 || length(entries)>16 {return Err("PBR needs one to 16 named materials");}
    return Ok(keys.ordered(entries));
}
pub fn prepare(definition:j.Json,lightsOverride:Option<j.Json>,config:Options)->Result<Option<Plan>,String> {
    if definition==j.null() || definition==j.boolean(false) {return Ok(None);}
    if !doc.object(definition) {return Err("PBR recipe needs an object");}
    let fields=v.fields(definition);
    let ordered=namedEntries(fields)?;
    let override=ramps.overrides(config.surfaceLightRamps)?;
    let materials=collectMaterials(ordered,override,config)?;
    let names=ordered.map(fn(row)=>row.key);
    let plan=assemble(fields,lightsOverride,config,names,materials)?;
    let layers=projections(names,v.get(fields,"projections"))?;
    return Ok(Some(Plan{..plan,projections:layers}));
}
fn assemble(fields:List<j.Member>,lightsOverride:Option<j.Json>,config:Options,names:List<String>,
        materials:List<Material>)->Result<Plan,String> {
    let defaultId=assigned(names,fields,"default")?;
    let rules=bindings(names,v.get(fields,"bindings"))?;
    let lamps=lights(v.get(fields,"lights"),lightsOverride)?;
    let env=environment(v.get(fields,"environment"))?;
    let exposure=number(fields,"exposure",1f64,"PBR exposure",0f64,32f64)?;
    let specular=sampling(fields,config)?;
    let active=foldl(materials,false,fn(m)=>fn(any)=>any || length(m.ramps.marks)>0);
    return Ok(Plan{names:names,materials:materials,bindings:rules,defaultId:defaultId,
        lights:lamps,environment:env,exposure:exposure,projections:[],specularSampling:specular,hasBands:active});
}
fn materialAt(plan:Plan,index:u32)->Option<Material> {
    if index==0 || index>length(plan.materials) {return None;}
    var out:Option<Material>=None;
    for item in plan.materials.drop(index-1).take(1) {out=Some(item);}
    return out;
}
pub fn resolve(plan:Plan,target:targets.Name)->u32 {
    var result:u32=plan.defaultId;
    for binding0 in plan.bindings {
        if foldl(binding0.select.fields,true,fn(field)=>fn(ok)=>ok && targets.matches(target,field)) {result=binding0.id;}
    }
    return result;
}
fn subject(chart:Option<Chart>)->art.Target {
    return chart.fold(fn(c)=>art.Target{..art.target(),object:c.objectId,entity:c.objectId,material:c.materialId,
        part:c.partId,surface:c.id},fn(e)=>art.target());
}
pub fn surface(plan:Plan,chart:Option<Chart>)->u32 {
    return resolve(plan,targets.Name{target:subject(chart),medium:targets.unnamed()});
}
fn weight(layer:packed.Projection,index:u32,position:r.Point)->f64 {
    if layer.id!=0f64 && layer.id!=f64_from_u32(index) {return 0f64;}
    let d=r.sub(position,point(layer.origin));
    return lighting.projection(d.x,d.y,d.z,layer.u,layer.v,layer.normal,layer.reach,layer.weight,layer.feather);
}
fn inherit(value:f64,sample:Option<f64>,other:f64)->f64 {
    return if value<0f64 {sample.fold(fn(x)=>x,fn(e)=>other)} else {value};
}
fn override(value:f64,projected:f64,amount:f64)->f64 {
    return if projected>=0f64 {lighting.projected(value,projected,amount)} else {value};
}
fn adjusted(material:Material,layers:List<packed.Projection>,index:u32,position:r.Point,base:Finish)->Finish {
    var rough:f64=inherit(material.values.roughness,base.roughness,0.45f64);
    var metal:f64=inherit(material.values.metalness,base.metalness,0f64);
    for layer in layers {
        let amount=weight(layer,index,position);
        if amount>0f64 {
            rough=override(rough,layer.roughness,amount);
            metal=override(metal,layer.metalness,amount);
        }
    }
    return Finish{roughness:Some(rough),metalness:Some(metal)};
}
pub fn finish(plan:Option<Plan>,index:u32,position:r.Point,roughness:Option<f64>,metalness:Option<f64>)->Finish {
    let base=Finish{roughness:roughness,metalness:metalness};
    return plan.fold(fn(q)=>materialAt(q,index).fold(fn(m)=>adjusted(m,q.projections,index,position,base),fn(e)=>base),fn(e)=>base);
}
