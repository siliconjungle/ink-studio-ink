module Studio.RenderMaterial;

import "std:json" as j;
import "pixel_values.ink" as v;
import "js_number.ink" as js;
import "portauthor_document.ink" as d;
import "render_material_controls.ink" as c;
import "render_material_surface.ink" as surface;
import "render_material_optics.ink" as optics;
import "lighting_materials.ink" as light;

// material-controls.js resolve / inspect. Numeric palette entries use
// RGB24 for authored palettes and the builder's low red byte when packed.
record Options {palette:List<j.Json>,packed:Bool,}
pub fn options()->Options {return Options{palette:[],packed:false};}
pub fn palette(words:List<u32>,packed:Bool)->Options {
    return Options{palette:words.map(fn(word)=>j.number(d.token(f64_from_u32(word)))),packed:packed};
}
record Prepared {controls:c.Controls,finish:light.Finish,surface:j.Json,optical:Option<optics.Slab>,model:j.Json,}
record Inspection {controls:c.Controls,dielectricF0:f64,effectiveTransmission:f64,layers:j.Json,optical:j.Json,model:j.Json,}
fn integer(n:f64)->Bool {return is_finite(n) && n==trunc(n);}
fn swatchIndex(input:j.Json)->u32 {
    let albedo=d.get(input,"albedo");
    if integer(v.number(albedo)) {return v.word(albedo,4294967295);}
    let ramp=v.items(d.get(input,"r"));
    if length(ramp)==0 {return 4294967295;}
    return v.word(ramp.at_or(length(ramp)-1,j.null()),4294967295);
}
fn fallback(input:j.Json)->Result<List<f64>,String> {
    let old=d.get(d.get(input,"surface"),"materialBaseColor");
    if old==j.null() {return Ok(c.white());}
    return c.color(old);
}
fn assigned(input:j.Json,p:Options)->Result<List<f64>,String> {
    let raw=p.palette.at_or(swatchIndex(input),j.null());
    let n=v.number(raw);
    if integer(n) {return Ok(light.pigment(js.uint32(n),p.packed));}
    if length(v.items(raw))==3 {return c.triple(raw,if p.packed {255f64} else {1f64});}
    return fallback(input);
}
fn tint(input:j.Json,p:Options,control:c.Controls)->Result<List<f64>,String> {
    if control.color!=None {return Ok(control.color.fold(fn(a)=>a,fn(unit)=>c.white()));}
    let albedo=d.get(input,"albedo");
    if j.as_text(albedo).fold(fn(text)=>true,fn(issue)=>false) || j.elements(albedo).fold(fn(xs)=>true,fn(issue)=>false) {
        return c.color(albedo);
    }
    if length(p.palette)==0 {return fallback(input);}
    return assigned(input,p);
}
fn finish(k:c.Controls,rgb:List<f64>)->light.Finish {
    let coat=k.coating;
    return light.finish(k.roughness.along,k.roughness.across,k.ior,k.metalness,k.transmission,
        rgb,coat.weight,coat.ior,coat.roughness);
}
fn model(input:j.Json,f:light.Finish,metal:f64)->j.Json {
    return d.overlay(d.get(input,"model"),[c.numeric("roughness",f.average),c.numeric("metallic",metal)]);
}
fn prepare(input:j.Json,p:Options,k:c.Controls)->Result<Prepared,String> {
    let rgb=tint(input,p,k)?;
    let authored=surface.base(input,rgb)?;
    let f=finish(k,rgb);
    let optical=optics.resolve(f,k,authored.override)?;
    return Ok(Prepared{controls:k,finish:f,surface:surface.resolve(authored,f,k),
        optical:optical,model:model(input,f,k.metalness)});
}
fn glass(input:j.Json,slab:optics.Slab)->List<j.Member> {
    let alpha=d.get(input,"a");
    let opacity=if alpha==j.null() {j.number("2.6")} else {alpha};
    return [d.member("optical",optics.descriptor(slab)),d.member("a",opacity)];
}
fn mapped(input:j.Json,p:Options)->Result<j.Json,String> {
    if !d.has(input,"controls") {return Ok(input);}
    let control=c.describe(d.get(input,"controls"))?;
    let q=prepare(input,p,control)?;
    let attrs=[d.member("controls",d.get(q.surface,"materialControls")),d.member("surface",q.surface)];
    let translucent=q.optical.fold(fn(s)=>glass(input,s),fn(unit)=>[]);
    return Ok(d.overlay(input,attrs.concat(translucent).concat([d.member("model",q.model)])));
}

// Resolve the innermost top first. A plain material, scalar or ramp can
// pass through unchanged, including at the end of a stack of top faces.
record Tops {head:j.Json,parents:List<j.Json>,}
fn descend(s:Tops)->Tops {
    return Tops{head:d.get(s.head,"top"),parents:[s.head].concat(s.parents)};
}
fn parent(child:Result<j.Json,String>,input:j.Json,p:Options)->Result<j.Json,String> {
    let top=child?;
    return mapped(d.overlay(input,[d.member("top",top)]),p);
}
// KIT.material.resolve
pub fn resolve(input:j.Json,p:Options)->Result<j.Json,String> {
    if !d.object(input) {return Ok(input);}
    let path=repeat_until(4294967295,Tops{head:input,parents:[]},fn(s)=>!d.object(d.get(s.head,"top")),fn(i)=>fn(s)=>descend(s));
    var result:Result<j.Json,String>=mapped(path.head,p);
    for item in path.parents {result=parent(result,item,p);}
    return result;
}
// KIT.material.inspect
pub fn inspect(input:j.Json,p:Options)->Result<Inspection,String> {
    let base=if d.has(input,"controls") {input} else {j.object([d.member("controls",input)])};
    let checked=resolve(d.get(base,"top"),p)?;
    let k=c.describe(d.get(base,"controls"))?;
    let q=prepare(base,p,k)?;
    let profile=q.optical.fold(fn(s)=>optics.descriptor(s),fn(unit)=>d.get(base,"optical"));
    return Ok(Inspection{controls:k,dielectricF0:q.finish.dielectricF0,effectiveTransmission:q.finish.transmission,
        layers:d.get(q.surface,"layers"),optical:profile,model:q.model});
}
