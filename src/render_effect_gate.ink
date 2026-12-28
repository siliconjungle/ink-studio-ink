module Studio.RenderEffectGate;

import "std:json" as j;
import "pixel_values.ink" as v;
import "render_stage_masks.ink" as masks;
import "render_mask_mapping.ink" as mapping;
import "render_effect_registry.ink" as reg;
import "render_effect_projection.ink" as projection;
import "render_effect_surface.ink" as source;
import "render_field_mask.ink" as fields;

// splat-effects.js fieldMask differs from a color-stage mask: it always
// reads a smooth scalar and follows the live surface capture time.
pub fn prepare(raw:j.Json,c:reg.Registry)->Result<Option<fields.Definition>,String> {
    if raw==j.null() || raw==j.boolean(false) {return Ok(None);}
    let m=v.fields(raw);
    if v.text(v.get(m,"type"))!="field" {return Err("Expected a named surface field mask");}
    let name=v.text(v.get(m,"field"));
    let channel=v.text(v.get(m,"channel"));
    if !reg.available(c,name,[channel]) {return Err("Unknown surface mask field or channel");}
    if foldl(c.inputs,false,fn(input)=>fn(found)=>found || name==input.name) {
        return Err("Use a supplied surface shader for masks with custom samplers");
    }
    let space=j.lookup(m,"space").fold(fn(x)=>v.text(x),fn(e)=>"rest");
    if space!="world" && space!="rest" {return Err("Expected world or rest surface coordinates");}
    let extent=projection.span(m);
    let map=mapping.projection(j.lookup(m,"projection"))?;
    let d=fields.Definition{name:name,channel:channel,projection:map,world:space=="world",
        lo:extent.u,hi:extent.v,mode:0,invert:v.flag(m,"invert",false)};
    if !fields.valid(d) {return Err("Expected an increasing surface field range");}
    return Ok(Some(d));
}
fn sample(d:fields.Definition,h:source.Incident,f:reg.Frame)->Result<f64,String> {
    let p=if d.world {h.sample.position} else {h.local};
    let uv=masks.project(d.projection,p);
    if !masks.validUV(uv) {return Ok(if d.invert {1f64} else {0f64});}
    let values=reg.values(f,d.name,p,uv)?;
    return Ok(fields.coverage(d,reg.at(values,d.channel)));
}
pub fn weight(gate:Option<fields.Definition>,h:source.Incident,f:reg.Frame)->Result<f64,String> {
    return match gate {None=>Ok(1f64),Some(d)=>sample(d,h,f),};
}
