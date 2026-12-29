module Studio.ShadePbrRamps;

import "std:json" as j;
import "pixel_values.ink" as v;
import "portauthor_document.ink" as doc;
import "render_shadow_art.ink" as art;
import "render_effect_ramp.ink" as light;
import "surface_look.ink" as surface;
import "shade_bands.ink" as bands;

record Ramps {diffuse:Option<light.Ramp>,highlight:Option<light.Ramp>,marks:List<bands.Stroke>,}

fn integer(value:j.Json)->Bool {
    let n=v.number(value);
    return is_finite(n) && n==trunc(n);
}
fn validRole(definition:j.Json,p:surface.Palette)->Bool {
    if !doc.has(definition,"role") {return true;}
    let role=doc.text(definition,"role");
    let indices=v.items(v.get(p.roles,role));
    return role!="" && length(indices)>=2 && length(indices.filter(fn(slot)=>!integer(slot)))==0;
}
fn compile(definition:j.Json,p:surface.Palette,specular:Bool)->Result<light.Ramp,String> {
    if !validRole(definition,p) {return Err("Lighting ramp needs a palette role with at least two swatches");}
    let ramp=light.prepare(definition,p)?;
    // Positions lie in [0,1] and the curve clamps left of its first
    // stop. Its amount at zero is exactly the first authored weight.
    let inactive=ramp.amount.fold(fn(path)=>path.first.value.r,fn(e)=>0f64);
    if specular && inactive!=0f64 {
        return Err("Lighting ramp must give zero weight to an inactive highlight");
    }
    return Ok(ramp);
}
fn named(raw:j.Json)->Bool {
    return doc.object(raw) && length(v.fields(raw).filter(fn(field)=>!art.named(field.key)))==0;
}
fn checkLayer(current:Result<Bool,String>,layer:j.Member)->Result<Bool,String> {
    let prior=current?;
    let stops=doc.get(layer.value,"stops");
    let rows=v.items(stops);
    if !j.elements(stops).fold(fn(xs)=>true,fn(e)=>false) || length(rows.filter(fn(row)=>integer(v.items(row).at_or(1,j.null()))))>0 {
        return Err("Surface ramp overrides need explicit hex or RGB light ramp stops");
    }
    let ramp=compile(layer.value,surface.Palette{colors:[],roles:[]},false)?;
    return Ok(true);
}
fn checkFinish(current:Result<Bool,String>,finish:j.Member)->Result<Bool,String> {
    let prior=current?;
    if !named(finish.value) {return Err("Expected a map of named layer ramps");}
    var valid:Result<Bool,String>=Ok(true);
    for layer in v.fields(finish.value) {valid=checkLayer(valid,layer);}
    return valid;
}
// Validate every override, including entries for materials absent from this plan.
fn overrides(input:Option<j.Json>)->Result<j.Json,String> {
    let raw=input.fold(fn(value)=>value,fn(unit)=>j.boolean(false));
    if raw==j.boolean(false) {return Ok(j.object([]));}
    if !named(raw) {return Err("Surface light ramps need a map of named finishes");}
    var state:Result<Bool,String>=Ok(true);
    for finish in v.fields(raw) {state=checkFinish(state,finish);}
    let checked=state?;
    return Ok(raw);
}
fn optional(settings:j.Json,replacement:j.Json,p:surface.Palette,specular:Bool)->Result<Option<light.Ramp>,String> {
    if replacement==j.null() && !doc.has(settings,"lightingRamp") {return Ok(None);}
    let input=if replacement==j.null() {doc.get(settings,"lightingRamp")} else {replacement};
    if input==j.boolean(false) {return Ok(None);}
    let ramp=compile(input,p,specular)?;
    return Ok(Some(ramp));
}
fn strokes(raw:j.Json,diffuse:Bool,enabled:Bool)->Result<List<bands.Stroke>,String> {
    let band=doc.get(raw,"shadowBand");
    if !doc.has(raw,"shadowBand") || band==j.boolean(false) {return Ok([]);}
    if !diffuse || !doc.object(band) || !v.only(v.fields(band),["strokes"]) {
        return Err("Shadow band needs an ordered stroke list on a diffuse lighting ramp");
    }
    return bands.prepare(doc.get(band,"strokes"),enabled);
}
fn prepare(raw:j.Json,override:j.Json,p:surface.Palette,enabled:Bool)->Result<Ramps,String> {
    let diffuse=optional(raw,doc.get(override,"diffuse"),p,false)?;
    let marks=strokes(raw,diffuse!=None,enabled)?;
    let highlight=optional(doc.get(raw,"highlight"),doc.get(override,"specular"),p,true)?;
    return Ok(Ramps{diffuse:diffuse,highlight:highlight,marks:marks});
}
fn mode(ramp:light.Ramp)->String {
    var interpolation:String="linear";
    for segment in ramp.color.segments.take(1) {interpolation=segment.mode;}
    return interpolation;
}
fn positions(ramp:light.Ramp)->List<f64> {
    return [ramp.color.first.x].concat(ramp.color.segments.map(fn(segment)=>segment.b.x));
}
