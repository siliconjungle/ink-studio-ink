module Studio.RenderEffectEnvironment;

import "rig.ink" as r;
import "geometry_math.ink" as geometry;
import "std:json" as j;
import "pixel_values.ink" as v;
import "surface_look.ink" as look;
import "portlook_core.ink" as core;
import "render_effect_ramp.ink" as ramps;

// surface-look.js reflection. KIT.splatEffects.surfaceSource supplies no sky
// capture callback, even for source "scene". Its fallback is the material's
// own environment, including palette overrides and the perturbed normal.
record Environment {
    sky:r.Point,horizon:r.Point,ground:r.Point,f0:f64,power:f64,
    steps:f64,
}
fn color(m:List<j.Member>,p:look.Palette,key:String,otherwise:r.Point)->Result<r.Point,String> {
    if !v.has(m,key) {return Ok(otherwise);}
    return ramps.pigment(p,v.get(m,key));
}
pub fn prepare(m:List<j.Member>,p:look.Palette,steps:f64)->Result<Environment,String> {
    let source=j.lookup(m,"source").fold(fn(a)=>v.text(a),fn(e)=>"material");
    if source!="scene" && source!="material" {return Err("Reflection source must be scene or material");}
    if !look.disabled(m,"lightingRamp") {return Err("A lighting ramp is unavailable for reflection");}
    if !v.only(m,["type","source","sky","horizon","ground","f0","power","steps","strength","lightingRamp","color","detailSize","stage"]) {
        return Err("Unsupported reflection property");
    }
    let f0=look.value(m,"f0",0.04f64);
    let power=look.value(m,"power",5f64);
    let levels=look.value(m,"steps",steps);
    if !is_finite(f0) || !is_finite(power) || !is_finite(levels) {return Err("Expected finite reflection controls");}
    let top=color(m,p,"sky",r.point(0.6f64,0.78f64,0.97f64))?;
    let middle=color(m,p,"horizon",r.point(0.86f64,0.91f64,0.97f64))?;
    let base=color(m,p,"ground",r.point(0.21f64,0.23f64,0.28f64))?;
    return Ok(Environment{sky:top,horizon:middle,ground:base,f0:f0,power:power,steps:levels});
}
pub fn reflected(env:Environment,n:r.Point,view:r.Point)->ramps.Response {
    let nv=r.sat(r.dot(n,view));
    let up=core.reflectionRay(n.y,nv,view.y);
    let tint=if up<0f64 {env.ground} else {env.sky};
    let rgb=geometry.lerp(env.horizon,tint,core.smooth(r.sat(geometry.abs(up)/0.8f64)));
    return ramps.Response{rgb:rgb,amount:core.fresnel(env.f0,nv,env.power)};
}
