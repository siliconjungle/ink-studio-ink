module StudioAuthorBindings;
import "std:json" as j;
import "portauthor_pixels.ink" as p;
import "portauthor_assets.ink" as data;
import "portauthor_references.ink" as a;
import "portauthor_document.ink" as d;

record Binding {index:j.Json,scale:List<f64>,offset:List<f64>,rotation:f64,factor:List<f64>,
    alphaMode:String,alphaCutoff:f64,opacity:f64,source:Option<u32>,wrap:List<String>,filter:String,error:String,}
// The retained importer supplies decoded accessor widths and counts.
record Access {index:u32,width:u32,count:u32,}
fn valid(access:List<Access>,index:j.Json,width:u32,count:u32)->Bool {
    let id=data.word(d.number(index));
    return length(access.filter(fn(row)=>row.index==id && row.width==width && row.count==count))>0;
}
fn fallback(row:j.Json,key:String,n:f64)->f64 {
    let value=d.get(row,key);
    return if value==j.null() {n} else {d.number(value)};
}
fn vector(row:j.Json,key:String,base:List<f64>)->List<f64> {
    let value=d.get(row,key);
    return if value==j.null() {base} else {data.numbers(value)};
}
fn lookup(doc:j.Json,key:String,index:j.Json)->j.Json {
    let rows=a.items(d.get(doc,key));
    let n=d.number(index);
    return if p.integer(n,0f64,f64_from_u32(length(rows))-1f64) {rows.at_or(data.word(n),j.null())} else {j.null()};
}
fn initial()->Binding {
    return Binding{index:j.null(),scale:[],offset:[],rotation:0f64,factor:[],alphaMode:"",alphaCutoff:0f64,
        opacity:1f64,source:None,wrap:[],filter:"",error:""};
}
fn bad(error:String)->Binding {return Binding{..initial(),error:error};}
fn factors(material:j.Json,pbr:j.Json,info:j.Json,channel:String)->Binding {
    let issue=string_concat("Invalid GLB ",string_concat(channel," factor"));
    if channel=="color" {
        let base=vector(pbr,"baseColorFactor",[1f64,1f64,1f64,1f64]);
        if !p.vector(base,4f64,0f64,1f64) {return bad(issue);}
        let mode=if d.get(material,"alphaMode")==j.null() {"OPAQUE"} else {d.text(material,"alphaMode")};
        let cutoff=fallback(material,"alphaCutoff",0.5f64);
        if !p.alpha(mode,cutoff,base.at_or(3,1f64)) {return bad("Invalid GLB alpha material");}
        return Binding{..initial(),factor:base.take(3),alphaMode:mode,alphaCutoff:cutoff,opacity:base.at_or(3,1f64)};
    }
    if channel=="normal" {
        let n=fallback(info,"scale",1f64);
        if !p.inRange(n,-16f64,16f64) {return bad(issue);}
        return Binding{..initial(),factor:[n,n,1f64]};
    }
    if channel=="roughness" {
        let n=fallback(pbr,"roughnessFactor",1f64);
        if !p.inRange(n,0f64,1f64) {return bad(issue);}
        return Binding{..initial(),factor:[n,n,n]};
    }
    let glow=vector(material,"emissiveFactor",[0f64,0f64,0f64]);
    let extension=d.get(d.get(material,"extensions"),"KHR_materials_emissive_strength");
    let gain=fallback(extension,"emissiveStrength",1f64);
    if !p.vector(glow,3f64,0f64,1f64) || !p.inRange(gain,0f64,16f64) {return bad(issue);}
    return Binding{..initial(),factor:glow.map(fn(n)=>n*gain)};
}
fn sampled(doc:j.Json,texture:j.Json,base:Binding)->Binding {
    let source=d.number(d.get(texture,"source"));
    let sampler=lookup(doc,"samplers",d.get(texture,"sampler"));
    let images=a.items(d.get(doc,"images"));
    if !p.integer(source,0f64,f64_from_u32(length(images))-1f64) || (d.has(texture,"sampler") && sampler==j.null()) {
        return bad("GLB texture needs an embedded PNG or JPEG image");
    }
    let x=p.wrapCode(fallback(sampler,"wrapS",10497f64));
    let y=p.wrapCode(fallback(sampler,"wrapT",10497f64));
    let filter=p.filterCode(fallback(sampler,"magFilter",9729f64));
    if x=="" || y=="" || filter=="" {return bad("Unsupported GLB texture sampler");}
    return Binding{..base,source:Some(data.word(source)),wrap:[x,y],filter:filter};
}
fn binding(doc:j.Json,part:j.Json,channel:String)->Binding {
    let material=lookup(doc,"materials",d.get(part,"material"));
    let pbr=d.get(material,"pbrMetallicRoughness");
    let owner=if channel=="color" || channel=="roughness" {pbr} else {material};
    let name=if channel=="color" {"baseColorTexture"} else {if channel=="normal" {"normalTexture"} else {
        if channel=="roughness" {"metallicRoughnessTexture"} else {"emissiveTexture"}}};
    let info=d.get(owner,name);
    let base=factors(material,pbr,info,channel);
    if base.error!="" || !d.has(owner,name) {return base;}
    let index=d.get(info,"index");
    let count=length(a.items(d.get(doc,"textures")));
    if !p.integer(d.number(index),0f64,f64_from_u32(count)-1f64) {return bad(string_concat("Invalid GLB ",string_concat(channel," binding")));}
    let transform=d.get(d.get(info,"extensions"),"KHR_texture_transform");
    let set=fallback(transform,"texCoord",fallback(info,"texCoord",0f64));
    let scale=vector(transform,"scale",[1f64,1f64]);
    let offset=vector(transform,"offset",[0f64,0f64]);
    let rotation=fallback(transform,"rotation",0f64);
    if !p.validUV(set,scale,offset,rotation) {return bad(string_concat("Invalid GLB ",string_concat(channel," coordinates")));}
    let uv=d.get(d.get(part,"attributes"),string_concat("TEXCOORD_",d.token(set)));
    return sampled(doc,lookup(doc,"textures",index),Binding{..base,index:uv,scale:scale,offset:offset,rotation:rotation});
}
pub fn baseColor(doc:j.Json,part:j.Json)->Binding {return binding(doc,part,"color");}
fn component(doc:j.Json,index:j.Json)->Bool {
    let row=lookup(doc,"accessors",index);
    let normalized=j.as_boolean(d.get(row,"normalized")).fold(fn(v)=>v,fn(e)=>false);
    return p.component(d.number(d.get(row,"componentType")),normalized);
}
fn primitive(doc:j.Json,attrs:j.Json,channel:String,index:j.Json,count:u32,read:List<Access>)->String {
    if !component(doc,index) || !valid(read,index,2,count) {
        return "Textured GLB primitives need valid texture coordinates";
    }
    if channel=="color" && d.has(attrs,"COLOR_0") && !component(doc,d.get(attrs,"COLOR_0")) {
        return "Textured GLB vertex colors need normalized channels";
    }
    var error:String="";
    if channel=="normal" {
        for key in ["NORMAL","TANGENT"] {
            if error=="" && d.has(attrs,key) {
                let attr=d.get(attrs,key);
                let row=lookup(doc,"accessors",attr);
                let width:u32=if key=="NORMAL" {3} else {4};
                if d.number(d.get(row,"componentType"))!=5126f64 || !valid(read,attr,width,count) {
                    error=string_concat("Normal-mapped GLB primitives need valid ",string_concat(key," data"));
                }
            }
        }
    }
    return error;
}
pub fn checkPrimitive(doc:j.Json,part:j.Json,count:u32,read:List<Access>)->String {
    var error:String="";
    for channel in p.channels() {
        if error=="" {
            let spec=binding(doc,part,channel);
            error=spec.error;
            if error=="" && spec.source.fold(fn(i)=>true,fn(unit)=>false) {
                error=primitive(doc,d.get(part,"attributes"),channel,spec.index,count,read);
            }
        }
    }
    return error;
}
