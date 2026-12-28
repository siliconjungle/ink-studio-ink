module Studio.RenderMaterialOptics;

import "std:json" as j;
import "pixel_values.ink" as v;
import "portauthor_document.ink" as d;
import "render_material_controls.ink" as c;
import "lighting_materials.ink" as light;

// optical-materials.js. An absent scattering tint is distinct from a
// black tint and occupies three negative channels in the packed profile.
record Depth {thickness:f64,scale:f64,}
record Slab {
    absorption:f64,reflection:f64,scattering:f64,coverage:f64,scatteringColor:Option<List<f64>>,
    reflectionColor:List<f64>,depth:Depth,
}
fn depth(m:List<j.Member>)->Result<Depth,String> {
    if !v.has(m,"depth") {return Ok(Depth{thickness:1f64,scale:1f64});}
    let fields=c.members(v.get(m,"depth"),["thickness","scale"])?;
    let thickness=c.amount(fields,"thickness",1f64,true);
    let scale=c.amount(fields,"scale",1f64,true);
    if !light.valid(thickness,0.0001f64,1024f64) {return Err("Optical thickness must be between 0.0001 and 1024");}
    if !light.valid(scale,0f64,32f64) {return Err("Optical depth scale must be between 0 and 32");}
    return Ok(Depth{thickness:thickness,scale:scale});
}
fn validated(q:Slab)->Result<Slab,String> {
    if !light.valid(q.absorption,0f64,32f64) {return Err("Absorption must be between 0 and 32");}
    if !c.unit(q.reflection) {return Err("Reflection must be between 0 and 1");}
    if !light.valid(q.scattering,0f64,32f64) {return Err("Scattering must be between 0 and 32");}
    if !c.unit(q.coverage) {return Err("Slab coverage must be between 0 and 1");}
    return Ok(q);
}
// KIT.optical.material
pub fn material(raw:j.Json)->Result<Slab,String> {
    let fields=c.members(raw,["absorption","reflection","scattering","scatteringColor","reflectionColor","depth","coverage"])?;
    let scatter=c.optional(fields,"scatteringColor")?;
    let mirror=c.optional(fields,"reflectionColor")?;
    let distance=depth(fields)?;
    let slab=Slab{absorption:c.amount(fields,"absorption",0f64,false),scattering:c.amount(fields,"scattering",0f64,false),
        coverage:c.amount(fields,"coverage",0f64,true),reflection:c.amount(fields,"reflection",0f64,false),
        scatteringColor:scatter,reflectionColor:mirror.fold(fn(a)=>a,fn(unit)=>c.white()),depth:distance};
    return validated(slab);
}
pub fn descriptor(q:Slab)->j.Json {
    let distance=j.object([c.numeric("thickness",q.depth.thickness),c.numeric("scale",q.depth.scale)]);
    let base=[c.numeric("absorption",q.absorption),c.numeric("reflection",q.reflection),
        c.numeric("scattering",q.scattering),c.numeric("coverage",q.coverage)];
    return j.object(base.concat(c.paint("scatteringColor",q.scatteringColor))
        .concat([c.vector("reflectionColor",q.reflectionColor),d.member("depth",distance)]));
}
// KIT.optical.pack
pub fn pack(q:Slab)->List<f64> {
    let tint=q.scatteringColor.fold(fn(t)=>t,fn(none)=>[]);
    return light.profile(q.absorption,q.scattering,q.reflection,q.depth.thickness,tint,
        q.depth.scale,q.reflectionColor,q.coverage);
}
fn present(value:j.Json)->Bool {
    return value!=j.null() && value!=j.boolean(false) && value!=j.text("") && v.number(value)!=0f64;
}
fn transmitted(f:light.Finish,control:c.Controls,override:j.Json)->j.Json {
    let settings=[c.numeric("coverage",f.coverage),c.numeric("reflection",f.dielectricF0),c.numeric("absorption",control.absorption)];
    let distance=d.overlay(j.object([c.numeric("thickness",control.thickness)]),v.fields(d.get(override,"depth")));
    let base=d.overlay(j.object(settings),v.fields(override));
    return d.overlay(base,[d.member("depth",distance)]);
}
// Only the authored override follows a live edit. A generated slab must
// disappear again when metalness or opacity cancels the through layer.
pub fn resolve(f:light.Finish,control:c.Controls,override:j.Json)->Result<Option<Slab>,String> {
    if f.transmission<=0f64 && !present(override) {return Ok(None);}
    let raw=if f.transmission>0f64 {transmitted(f,control,override)} else {override};
    let slab=material(raw)?;
    return Ok(Some(slab));
}
