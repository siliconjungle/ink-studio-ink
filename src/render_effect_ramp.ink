module Studio.RenderEffectRamp;

import "rig.ink" as r;
import "geometry_math.ink" as geometry;
import "js_number.ink" as number;
import "render_stage_curves.ink" as curves;
import "render_color_stages.ink" as stages;
import "surface_look.ink" as look;
import "portlens_stages.ink" as display;
import "std:json" as j;
import "pixel_values.ink" as v;

// SurfaceLook.prepareLightingRamp. Unlike a display LUT, this transfer
// interpolates authored normalized colors before the first quantization.
record Ramp {color:curves.Path,amount:Option<curves.Path>,}
record Pins {x:List<f64>,paints:List<j.Json>,weights:List<f64>,mode:String,}
record Response {rgb:r.Point,amount:f64,}
fn unit(x:f64)->Bool {return x>=0f64 && x<=1f64;}
fn clamped(c:r.Point)->r.Point {
    return r.point(display.clamp(c.x),display.clamp(c.y),display.clamp(c.z));
}
fn pigment(p:look.Palette,q:j.Json)->Result<r.Point,String> {
    let raw=look.color(q,p);
    if !is_finite(raw.x) || !is_finite(raw.y) || !is_finite(raw.z) {return Err("Unknown surface color");}
    return Ok(clamped(raw));
}
fn roles(m:List<j.Member>,p:look.Palette,mode:String,weights:List<f64>)->Result<Pins,String> {
    let id=v.text(v.get(m,"role"));
    let rows=v.items(v.get(p.roles,id));
    let n=length(rows);
    let pos=v.items(v.get(m,"positions"));
    if n<2 || id=="" || (v.has(m,"positions") && length(pos)!=n) {
        return Err("Light ramp positions must match the supplied palette role");
    }
    let xs=rows.map_indexed(fn(i)=>fn(q)=>if length(pos)==0 {
        f64_from_u32(i)/f64_from_u32(n-1)
    } else {v.number(pos.at_or(i,j.null()))});
    return Ok(Pins{x:xs,paints:rows,weights:weights,mode:mode});
}
fn pins(raw:j.Json,p:look.Palette)->Result<Pins,String> {
    let m=v.fields(raw);
    let role=v.has(m,"role");
    if !v.only(m,["role","positions","stops","interpolation","weights"]) ||
        role==v.has(m,"stops") || (!role && v.has(m,"positions")) {
        return Err("Expected explicit light stops or a palette role");
    }
    let mode=j.lookup(m,"interpolation").fold(fn(q)=>v.text(q),fn(unit)=>"linear");
    let weights=v.items(v.get(m,"weights")).map(fn(q)=>v.number(q));
    if v.has(m,"weights") && length(weights)==0 {return Err("Expected light ramp weights");}
    if role {return roles(m,p,mode,weights);}
    let rows=v.items(v.get(m,"stops")).map(fn(q)=>v.items(q));
    if foldl(rows,false,fn(row)=>fn(bad)=>bad || length(row)!=2) {return Err("Expected light stop pairs");}
    return Ok(Pins{x:rows.map(fn(row)=>v.number(row.at_or(0,j.null()))),
        paints:rows.map(fn(row)=>row.at_or(1,j.null())),weights:weights,mode:mode});
}
fn build(keys:Pins,p:look.Palette,scalar:Bool)->Result<curves.Path,String> {
    var rows:Buffer<curves.Knot>=Buffer.empty();
    var i:u32=0;
    var valid:Bool=true;
    for x in keys.x {
        let weight=keys.weights.at_or(i,0f64);
        let sample:Result<r.Point,String>=if scalar {Ok(r.point(weight,weight,weight))} else {pigment(p,keys.paints.at_or(i,j.null()))};
        valid=valid && unit(x) && (if scalar {unit(weight)} else {sample.fold(fn(c)=>true,fn(e)=>false)});
        let c=sample.fold(fn(c)=>c,fn(e)=>r.zero());
        rows=rows.push(curves.Knot{x:x,value:stages.rgb(c.x,c.y,c.z),mode:keys.mode,incoming:None,outgoing:None});
        i=i+1;
    }
    if !valid {return Err("Light ramp stops and weights must be in range");}
    let all=rows.freeze();
    let zero=curves.Knot{x:0f64,value:stages.rgb(0f64,0f64,0f64),mode:"linear",incoming:None,outgoing:None};
    return curves.build(all.at_or(0,zero),all.drop(1),if scalar {1} else {0},false);
}
pub fn prepare(raw:j.Json,p:look.Palette)->Result<Ramp,String> {
    let k=pins(raw,p)?;
    let n=length(k.x);
    let mode=k.mode=="linear" || k.mode=="smooth" || k.mode=="step" || k.mode=="bezier";
    if !mode || n<2 || n>256 || (length(k.weights)>0 && length(k.weights)!=n) {
        return Err("Invalid interpolation or mismatched light ramp lengths");
    }
    let color=build(k,p,false)?;
    if length(k.weights)==0 {return Ok(Ramp{color:color,amount:None});}
    let amount=build(k,p,true)?;
    return Ok(Ramp{color:color,amount:Some(amount)});
}
pub fn response(q:Ramp,level:f64)->Response {
    let c=curves.sample(q.color,level);
    let amount=q.amount.fold(fn(path)=>curves.sample(path,level).r,fn(unit)=>1f64);
    return Response{rgb:r.point(c.r,c.g,c.b),amount:amount};
}
// With no amount curve a diffuse ramp supplies the full tint. Highlight
// layers retain their computed specular, sheen or fiber intensity.
pub fn shine(q:Ramp,level:f64)->Response {
    let tint=response(q,level);
    return if q.amount==None {Response{..tint,amount:level}} else {tint};
}
fn optional(m:List<j.Member>,p:look.Palette)->Result<Option<Ramp>,String> {
    if look.disabled(m,"lightingRamp") {return Ok(None);}
    let result=prepare(v.get(m,"lightingRamp"),p)?;
    return Ok(Some(result));
}
// Only diffuse lighting substitutes full opacity when the authored ramp
// omits an amount curve. Other layers keep their model response.
fn highlight(stops:Option<Ramp>,rgb:r.Point,t:f64)->Response {
    if stops==None {return Response{rgb:rgb,amount:t};}
    return stops.fold(fn(path)=>shine(path,r.sat(t)),fn(e)=>Response{rgb:rgb,amount:t});
}
fn mix(before:r.Point,tint:Response,strength:f64,steps:f64)->r.Point {
    let weight=r.sat(strength*tint.amount);
    let amount=if steps>1f64 {number.round(steps*weight)/steps} else {weight};
    return geometry.lerp(before,tint.rgb,amount);
}
