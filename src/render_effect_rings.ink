module Studio.RenderEffectRings;

import "rig.ink" as r;
import "render_ring_sampler.ink" as rings;
import "render_effect_lighting.ink" as light;
import "surface_look.ink" as look;
import "pixel_values.ink" as v;
import "std:json" as j;

// surface-look.js permits signed amplitude and skew axes on an authored
// normal. This differs from KIT.ripple.field, which needs perpendicular
// axes and a nonnegative amplitude for the reusable frame contract.
fn source(item:j.Json,axes:rings.Axes,id:u64)->Result<rings.Pulse,String> {
    let m=v.fields(item);
    let period:Option<f64>=if v.has(m,"repeat") {Some(v.number(v.get(m,"repeat")))} else {None};
    let d=rings.Drop{at:look.vector(v.get(m,"at")),start:look.value(m,"start",0f64),
        period:period,strength:look.value(m,"strength",1f64)};
    if !rings.valid(d) {return Err("Each ripple drop needs finite XYZ, time, strength and a positive repeat");}
    return Ok(rings.project(axes,d,id));
}
fn append(q:Result<List<rings.Pulse>,String>,item:j.Json,axes:rings.Axes,id:u64)->Result<List<rings.Pulse>,String> {
    let rows=q?;
    let pulse=source(item,axes,id)?;
    return Ok(rows.concat([pulse]));
}
fn pulses(m:List<j.Member>,axes:rings.Axes)->Result<List<rings.Pulse>,String> {
    let raw=j.elements(v.get(m,"drops")).map_err(fn(e)=>"Ripple normal needs a drop list")?;
    if length(raw)>64 {return Err("Ripple rings need a list of up to 64 drops");}
    var result:Result<List<rings.Pulse>,String>=Ok([]);
    var id:u64=1;
    for item in raw {
        result=append(result,item,axes,id);
        id=id+1;
    }
    return result;
}
fn prepare(m:List<j.Member>,axis:r.Point,across:r.Point,amp:f64,scale:f64)->Result<rings.Normal,String> {
    let speed=look.value(m,"speed",1f64);
    let width=look.value(m,"width",scale*2.5f64);
    let damping=look.value(m,"damping",0.3f64);
    if !is_finite(damping) || !is_finite(width) || !is_finite(speed) {return Err("Expected finite ripple settings");}
    let y=r.identity().y;
    let axes=rings.Axes{along:light.unit(axis,y),across:light.unit(across,y)};
    let shape=rings.Shape{amplitude:amp,scale:scale,width:r.max(0.001f64,width),damping:r.max(0f64,damping)};
    let sources=pulses(m,axes)?;
    return Ok(rings.Normal{axes:axes,shape:shape,speed:r.max(0.001f64,speed),sources:sources});
}
