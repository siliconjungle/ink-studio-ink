module Studio.RenderEffectFinish;
import "std:json" as j;
import "pixel_values.ink" as v;
import "rig.ink" as r;
import "geometry_math.ink" as geometry;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "surface_look.ink" as look;
import "splats_effects.ink" as fx;
import "portlook_core.ink" as core;
import "render_effect_ramp.ink" as ramps;
import "render_effect_lighting.ink" as light;

// surface-look.js tangent, bump and view-dependent light responses.
// Work in local material coordinates. World-space projections still receive
// the unmodified incident position and the original geometric normal.
record Grain {kind:String,along:r.Point,across:r.Point,scale:f64,}
record Bump {noise:Bool,axis:r.Point,across:r.Point,amplitude:f64,scale:f64,speed:f64,}
record Shape {origin:r.Point,scale:f64,seed:f64,grain:Grain,bump:Bump,}
record Face {axis:light.Geometry,tangent:r.Point,side:r.Point,half:r.Point,position:r.Point,}
record Gloss {
    kind:String,color:r.Point,ramp:Option<ramps.Ramp>,cosine:f64,sine:f64,shadow:Bool,
    u:f64,v:f64,axis:r.Point,scale:f64,figure:f64,shift:f64,power:f64,directional:f64,steps:f64,
}
fn finite(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn vector(raw:j.Json,fallback:r.Point)->r.Point {
    let name=v.text(raw);
    if name=="x" {return r.identity().x;}
    if name=="y" {return r.identity().y;}
    if name=="z" {return r.identity().z;}
    let p=look.vector(raw);
    return if finite(p) {p} else {fallback};
}
fn positive(x:f64)->f64 {return r.max(0.001f64,x);}
fn direction(raw:j.Json)->Grain {
    let m=v.fields(raw);
    let kind=v.text(v.get(m,"type"));
    let x=r.identity().x;
    let y=r.identity().y;
    if kind=="circular" {return Grain{kind:kind,along:vector(v.get(m,"axis"),y),across:y,scale:1f64};}
    if kind=="weave" {
        return Grain{kind:kind,along:vector(v.get(m,"along"),x),across:vector(v.get(m,"across"),y),
            scale:positive(look.value(m,"scale",0.2f64))};
    }
    return Grain{kind:"fixed",along:vector(raw,x),across:y,scale:1f64};
}
fn variation(raw:j.Json)->Result<Bump,String> {
    let m=v.fields(raw);
    let name=v.text(v.get(m,"type"));
    let amp=look.value(m,"amplitude",0f64);
    let scale=look.value(m,"scale",0.3f64);
    let speed=look.value(m,"speed",0f64);
    let cadence=v.text(v.get(m,"cadence"));
    if raw!=j.null() && raw!=j.boolean(false) && !j.members(raw).fold(fn(q)=>true,fn(e)=>false) {
        return Err("Surface normal variation must be an object");
    }
    if !is_finite(amp) || !is_finite(scale) || !is_finite(speed) ||
        (name!="" && name!="waves" && name!="noise") || (cadence!="" && cadence!="scene" && cadence!="water") {
        return Err("Expected a finite noise or wave normal variation");
    }
    return Ok(Bump{noise:name=="noise",axis:vector(v.get(m,"axis"),r.identity().x),
        across:vector(v.get(m,"cross"),r.identity().z),amplitude:amp,scale:positive(scale),speed:speed});
}
fn flat()->Shape {
    let frame=r.identity();
    let grain=Grain{kind:"fixed",along:frame.x,across:frame.y,scale:1f64};
    let bump=Bump{axis:frame.x,across:frame.z,noise:false,amplitude:0f64,scale:0.3f64,speed:0f64};
    return Shape{grain:grain,bump:bump,origin:r.zero(),scale:1f64,seed:0f64};
}
pub fn shape(raw:j.Json)->Result<Shape,String> {
    let m=v.fields(raw);
    let origin=look.axis(m,"origin",r.zero());
    let scale=look.value(m,"scale",1f64);
    let seed=look.value(m,"seed",0f64);
    let grain=direction(v.get(m,"direction"));
    let bump=variation(v.get(m,"normal"))?;
    if !finite(origin) || !is_finite(scale) || !is_finite(seed) || !is_finite(grain.scale) {
        return Err("Expected a finite origin, scale, seed and grain");
    }
    return Ok(Shape{origin:origin,scale:positive(scale),seed:seed,grain:grain,bump:bump});
}
fn grainAxis(g:Grain,p:r.Point)->r.Point {
    if g.kind=="circular" {return r.cross(g.along,p);}
    if g.kind=="weave" {
        let lattice=floor(r.dot(g.along,p)/g.scale)+floor(r.dot(g.across,p)/g.scale);
        return if number.bit_and(lattice,1f64)==1f64 {g.along} else {g.across};
    }
    return g.along;
}
fn tangent(axis:r.Point,n:r.Point)->r.Point {
    let t=r.sub(axis,r.scale(n,r.dot(axis,n)));
    let up=if geometry.abs(n.x)<0.8f64 {r.identity().x} else {r.identity().y};
    return light.unit(t,light.unit(r.cross(up,n),r.identity().y));
}
fn variationAt(b:Bump,p:r.Point,seed:f64,t:f64)->fx.UV {
    if b.noise {
        return fx.UV{u:2f64*core.noise(p.x,p.y,p.z,b.scale,seed)-1f64,
            v:2f64*core.noise(p.x,p.y,p.z,b.scale,seed+1f64)-1f64};
    }
    let u=r.dot(p,b.axis)/b.scale;
    let y=r.dot(p,b.across)/b.scale;
    let phase=t*b.speed;
    return fx.UV{u:core.waveA(r.tau(),u,y,phase),v:core.waveB(r.tau(),y,u,phase)};
}
fn bumped(s:Shape,n:r.Point,t:r.Point,p:r.Point,time:f64,footprint:f64)->r.Point {
    let b=s.bump;
    if b.amplitude==0f64 {return n;}
    let gain=fx.coverage(footprint,0.35f64*b.scale,0.85f64*b.scale,0,true);
    if gain==0f64 {return n;}
    let slope=variationAt(b,p,s.seed,time);
    let offset=r.add(r.scale(t,slope.u),r.scale(r.cross(n,t),slope.v));
    return light.unit(r.add(n,r.scale(offset,gain*b.amplitude)),n);
}
pub fn orient(s:Shape,q:light.Geometry,point:r.Point,time:f64,footprint:f64)->Face {
    let p=geometry.divide(r.sub(point,s.origin),s.scale);
    let t=tangent(grainAxis(s.grain,p),q.normal);
    let n=bumped(s,q.normal,t,p,time,footprint/s.scale);
    let axis=tangent(t,n);
    let half=light.unit(r.add(q.view,q.sun),n);
    return Face{axis:light.Geometry{..q,normal:n},tangent:axis,side:r.cross(n,axis),half:half,position:p};
}
pub fn supported(kind:String)->Bool {return kind=="specular" || kind=="sheen" || kind=="fiber";}
fn widths(m:List<j.Member>)->Result<fx.UV,String> {
    let raw=v.get(m,"roughness");
    let pair=v.items(raw);
    let single=look.value(m,"roughness",0.22f64);
    if is_finite(single) {return Ok(fx.UV{u:positive(single),v:positive(single)});}
    let a=v.number(pair.at_or(0,j.null()));
    let b=v.number(pair.at_or(1,j.null()));
    if length(pair)!=2 || !is_finite(a) || !is_finite(b) {return Err("Expected one roughness or an along/across pair");}
    return Ok(fx.UV{u:positive(a),v:positive(b)});
}
fn ramp(m:List<j.Member>,p:look.Palette)->Result<Option<ramps.Ramp>,String> {
    if look.disabled(m,"lightingRamp") {return Ok(None);}
    let result=ramps.prepare(v.get(m,"lightingRamp"),p)?;
    return Ok(Some(result));
}
fn valid(g:Gloss)->Bool {
    return supported(g.kind) && is_finite(g.sine) && is_finite(g.cosine) && is_finite(g.scale) &&
        is_finite(g.figure) && is_finite(g.shift) && is_finite(g.power) && is_finite(g.steps) && is_finite(g.directional);
}
pub fn prepare(m:List<j.Member>,p:look.Palette,steps:f64)->Result<Gloss,String> {
    let raw=j.lookup(m,"color").fold(fn(a)=>a,fn(e)=>j.text("#ffffff"));
    let c=ramps.pigment(p,raw)?;
    let stops=ramp(m,p)?;
    let angle=look.value(m,"rotation",0f64);
    let w=widths(m)?;
    let g=Gloss{kind:v.text(v.get(m,"type")),color:c,ramp:stops,cosine:math.cos(angle),sine:math.sin(angle),
        shadow:v.get(m,"shadow")!=j.boolean(false),u:w.u,v:w.v,axis:vector(v.get(m,"axis"),r.identity().y),
        scale:positive(look.value(m,"scale",0.5f64)),figure:look.value(m,"figure",0f64),
        shift:look.value(m,"shift",0f64),power:look.value(m,"power",2f64),
        directional:look.value(m,"directional",0f64),steps:look.value(m,"steps",steps)};
    if !valid(g) {return Err("Invalid surface highlight");}
    return Ok(g);
}
fn along(g:Gloss,f:Face,p:r.Point)->f64 {return r.dot(p,f.tangent)*g.cosine+r.dot(p,f.side)*g.sine;}
fn level(g:Gloss,f:Face)->f64 {
    let a=f.axis;
    if g.kind=="sheen" {
        return core.sheen(r.sat(r.dot(a.normal,a.view)),g.power,along(g,f,a.view),r.sat(g.directional));
    }
    let ht=along(g,f,f.half);
    let nt=r.dot(f.half,a.normal);
    let nl=r.dot(a.normal,a.sun);
    let visibility=if g.shadow {a.visibility} else {1f64};
    if g.kind=="fiber" {
        let tilt=g.figure*math.sin(r.dot(f.position,g.axis)*r.tau()/g.scale);
        return core.fiberResponse(ht+tilt*nt-g.shift,g.u,nl,visibility);
    }
    let hb=r.dot(f.half,f.side)*g.cosine-r.dot(f.half,f.tangent)*g.sine;
    return core.specularResponse(nt,ht,hb,nl,visibility,false,0f64,g.u,g.v);
}
fn response(g:Gloss,t:f64)->ramps.Response {
    if g.ramp==None {return ramps.Response{rgb:g.color,amount:t};}
    return g.ramp.fold(fn(path)=>ramps.shine(path,r.sat(t)),fn(e)=>ramps.Response{rgb:g.color,amount:t});
}
pub fn apply(g:Gloss,f:Face,before:r.Point,strength:f64)->r.Point {
    let tint=response(g,level(g,f));
    let weight=r.sat(strength*tint.amount);
    let amount=if g.steps>1f64 {number.round(g.steps*weight)/g.steps} else {weight};
    return geometry.lerp(before,tint.rgb,amount);
}
