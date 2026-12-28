module Studio.RenderEffectLighting;

import "rig.ink" as r;
import "geometry_math.ink" as geometry;
import "js_math.ink" as math;
import "render_effect_environment.ink" as env;
import "std:json" as j;
import "pixel_values.ink" as v;
import "surface_look.ink" as look;
import "facing_colors.ink" as views;
import "portlook_core.ink" as light;
import "portlens_stages.ink" as display;
import "render_effect_ramp.ink" as ramps;
import "render_effect_surface.ink" as source;
import "render_effect_emitter.ink" as emitter;
import "render_frame_splats.ink" as frame;
import "splats_frames.ink" as world;

// SurfaceLook.prepare and shade for surface-bound emitters. Compile the
// material once. Light direction, visibility, pose and view remain live.
// Additional shader families can use render_effect_surface.select directly.
record Binding {surface:look.Surface,sun:r.Point,}
record Scene {
    surfaces:List<Binding>,palette:List<u32>,roles:j.Json,
    materialAlbedo:List<u32>,surfaceLight:List<light.LightKey>,
}
record Opacity {facing:f64,grazing:f64,power:f64,}
record Paint {rgb:r.Point,blend:String,}
record Diffuse {ramp:ramps.Ramp,wrap:f64,shadow:Bool,steps:f64,}
enum Kind {Ink(Paint),Light(Diffuse),Reflection(env.Environment),}
record Layer {kind:Kind,strength:f64,material:Bool,}
record Material {sun:r.Point,profile:views.Profile,opacity:Opacity,base:List<Layer>,lit:List<Layer>,}
record Prepared {
    selector:source.Source,materials:List<Material>,albedo:List<u32>,keys:List<light.LightKey>,
}
record Geometry {normal:r.Point,view:r.Point,sun:r.Point,visibility:f64,}

pub fn binding(settings:j.Json)->Binding {
    return Binding{surface:look.Surface{settings:settings,facingRamp:None},sun:r.point(-0.55f64,0.72f64,0.43f64)};
}
pub fn scene(surfaces:List<Binding>)->Scene {
    return Scene{surfaces:surfaces,palette:[],roles:j.object([]),materialAlbedo:[],surfaceLight:[]};
}
fn unit(p:r.Point,fallback:r.Point)->r.Point {
    let len=geometry.len(p);
    return if len>1e-8f64 {geometry.divide(p,len)} else {fallback};
}
fn sky()->r.Point {return r.point(0f64,1f64,0f64);}
fn triple(a:List<f64>)->r.Point {return r.point(a.at_or(0,0f64),a.at_or(1,0f64),a.at_or(2,0f64));}
fn track(keys:List<light.LightKey>)->Result<List<light.LightKey>,String> {
    var t:f64=-1f64;
    var valid:Bool=true;
    var normalized:Buffer<light.LightKey>=Buffer.empty();
    for k in keys {
        let p=triple(k.direction);
        let len=geometry.len(p);
        valid=valid && is_finite(k.time) && k.time>=0f64 && k.time>t && length(k.direction)==3 && is_finite(len) && len>=1e-8f64;
        let v3=unit(p,sky());
        normalized=normalized.push(light.LightKey{time:k.time,direction:[v3.x,v3.y,v3.z]});
        t=k.time;
    }
    if !valid {return Err("Surface light keys need ordered nonnegative times and finite directions");}
    return Ok(normalized.freeze());
}
fn opacity(raw:j.Json)->Result<Opacity,String> {
    let q=v.fields(raw);
    let o=Opacity{facing:look.value(q,"facing",1f64),grazing:look.value(q,"grazing",1f64),power:look.value(q,"power",3f64)};
    if !is_finite(o.facing) || !is_finite(o.grazing) || !is_finite(o.power) {return Err("Expected finite surface opacity");}
    return Ok(o);
}
fn paint(m:List<j.Member>,palette:look.Palette)->Result<Kind,String> {
    let pattern=j.lookup(m,"pattern").fold(fn(q)=>v.text(q),fn(unit)=>"solid");
    let blend=j.lookup(m,"blend").fold(fn(q)=>v.text(q),fn(unit)=>"mix");
    if pattern!="solid" || !v.only(m,["type","color","strength","stage","blend","pattern","ink","space","detailSize"]) {
        return Err("A patterned or masked emitter requires a supplied surface shader");
    }
    if blend!="mix" && blend!="add" && blend!="multiply" {return Err("Unknown surface color blend");}
    let raw=j.lookup(m,"color").fold(fn(q)=>q,fn(unit)=>j.text("#ffffff"));
    let rgb=ramps.pigment(palette,raw)?;
    return Ok(Kind.Ink(Paint{rgb:rgb,blend:blend}));
}
fn diffuse(m:List<j.Member>,p:look.Palette,steps:f64)->Result<Kind,String> {
    if !v.only(m,["type","strength","lightingRamp","steps","wrap","shadow","color","detailSize"]) {
        return Err("A painted light band requires a supplied surface shader");
    }
    let wrap=look.value(m,"wrap",0f64);
    let levels=look.value(m,"steps",steps);
    if !display.normalized(wrap) || !is_finite(levels) {return Err("Invalid diffuse wrap or steps");}
    let ramp=ramps.prepare(v.get(m,"lightingRamp"),p)?;
    return Ok(Kind.Light(Diffuse{ramp:ramp,wrap:wrap,steps:levels,shadow:v.get(m,"shadow")!=j.boolean(false)}));
}
fn kind(m:List<j.Member>,p:look.Palette,steps:f64)->Result<Kind,String> {
    let name=v.text(v.get(m,"type"));
    if name=="projected" || name=="tint" {return paint(m,p);}
    if name=="diffuse" {return diffuse(m,p,steps);}
    if name=="reflection" {
        let values=env.prepare(m,p,steps)?;
        return Ok(Kind.Reflection(values));
    }
    return Err("Expected a projected, tint, reflection or diffuse surface layer or a supplied shader");
}
// Surface order, local color roles, visibility and material/lit separation
// are shared by the static path and by registered projected programs.
record Job {fields:List<j.Member>,strength:f64,material:Bool,}
record Recipe {surface:Material,palette:look.Palette,steps:f64,jobs:List<Job>,}
fn append(prior:List<Job>,raw:j.Json)->Result<List<Job>,String> {
    if raw==j.null() || raw==j.boolean(false) || look.isDirectionalLayer(raw) {return Ok(prior);}
    let fields=v.fields(raw);
    let strength=look.value(fields,"strength",1f64);
    if strength==0f64 {return Ok(prior);}
    let stage=j.lookup(fields,"stage").fold(fn(a)=>v.text(a),fn(unit)=>"lit");
    let pigment=light.paintType(v.text(v.get(fields,"type")));
    if !is_finite(strength) || (pigment && stage!="material" && stage!="lit") {return Err("Invalid surface strength or paint stage");}
    return Ok(prior.concat([Job{fields:fields,strength:display.clamp(strength),material:pigment && light.materialStage(stage)}]));
}
fn layers(fields:List<j.Member>,steps:f64)->Result<List<Job>,String> {
    let raw=v.get(fields,"layers");
    if !is_finite(steps) || (v.has(fields,"layers") && !j.members(raw).fold(fn(a)=>true,fn(e)=>false)) {
        return Err("Expected named surface layers and finite lighting steps");
    }
    var pending:Result<List<Job>,String>=Ok([]);
    for row in v.fields(raw) {
        pending=match pending {Ok(prior)=>append(prior,row.value),Err(msg)=>Err(msg),};
    }
    return pending;
}
fn recipe(s:Binding,sceneInfo:Scene)->Result<Recipe,String> {
    let settings=s.surface.settings;
    let fields=v.fields(settings);
    let p=look.bindRoles(settings,sceneInfo.palette,sceneInfo.roles)?;
    let profile=look.profile(s.surface,sceneInfo.palette,sceneInfo.roles)?;
    let alpha=opacity(v.get(fields,"opacity"))?;
    let steps=look.value(fields,"steps",0f64);
    let jobs=layers(fields,steps)?;
    let bare=Material{sun:unit(s.sun,sky()),profile:profile,opacity:alpha,base:[],lit:[]};
    return Ok(Recipe{surface:bare,palette:p,steps:steps,jobs:jobs});
}
fn staticLayer(row:Job,plan:Recipe)->Result<Layer,String> {
    let rule=kind(row.fields,plan.palette,plan.steps)?;
    return Ok(Layer{kind:rule,strength:row.strength,material:row.material});
}
fn material(s:Binding,sceneInfo:Scene)->Result<Material,String> {
    let fields=v.fields(s.surface.settings);
    if !look.disabled(fields,"normal") || !look.disabled(fields,"rainRipple") {
        return Err("Normal perturbations require a supplied surface shader");
    }
    let plan=recipe(s,sceneInfo)?;
    var state:Result<List<Layer>,String>=Ok([]);
    for job in plan.jobs {
        state=match state {
            Err(msg)=>Err(msg),
            Ok(prior)=>match staticLayer(job,plan) {Ok(item)=>Ok(prior.concat([item])),Err(msg)=>Err(msg),},
        };
    }
    let rows=state?;
    return Ok(Material{..plan.surface,base:rows.filter(fn(row)=>row.material),lit:rows.filter(fn(row)=>!row.material)});
}
fn materials(config:Scene)->Result<List<Material>,String> {
    var state:Result<List<Material>,String>=Ok([]);
    for s in config.surfaces {
        state=match state {
            Err(reason)=>Err(reason),
            Ok(all)=>match material(s,config) {Ok(m)=>Ok(all.concat([m])),Err(reason)=>Err(reason),},
        };
    }
    return state;
}
fn sourcePlan(w:world.World,config:Scene,o:source.Options)->Result<Prepared,String> {
    let names=config.surfaces.map(fn(s)=>v.text(v.get(v.fields(s.surface.settings),"name")));
    let selector=source.surfaceSource(w,names,o)?;
    if !o.lit {return Ok(Prepared{selector:selector,materials:[],albedo:[],keys:[]});}
    let keys=track(config.surfaceLight)?;
    return Ok(Prepared{selector:selector,materials:[],albedo:config.materialAlbedo,keys:keys});
}
pub fn prepare(w:world.World,config:Scene,o:source.Options)->Result<Prepared,String> {
    let p=sourcePlan(w,config,o)?;
    if !o.lit {return Ok(p);}
    let compiled=materials(config)?;
    return Ok(Prepared{..p,materials:compiled});
}

fn transmission(a:Opacity,q:Geometry)->f64 {
    let n=display.clamp(r.dot(q.normal,q.view));
    return display.clamp(r.mix(a.facing,a.grazing,math.pow(1f64-n,a.power)));
}
fn channel(mode:String,a:f64,b:f64,t:f64)->f64 {return display.clamp(light.compose(mode,a,b,t));}
fn tone(before:r.Point,p:Paint,t:f64)->r.Point {
    return r.point(channel(p.blend,before.x,p.rgb.x,t),channel(p.blend,before.y,p.rgb.y,t),channel(p.blend,before.z,p.rgb.z,t));
}
fn lighting(before:r.Point,d:Diffuse,t:f64,s:Geometry)->r.Point {
    let nl=light.diffuse(r.dot(s.normal,s.sun),d.wrap);
    let level=light.shadowLevel(nl,0f64,if d.shadow {s.visibility} else {1f64});
    let lit=ramps.response(d.ramp,level);
    return ramps.mix(before,lit,t,d.steps);
}
fn layer(before:r.Point,row:Layer,s:Geometry)->r.Point {
    return match row.kind {
        Kind.Ink(p)=>tone(before,p,row.strength),
        Kind.Light(d)=>lighting(before,d,row.strength,s),
        Kind.Reflection(e)=>ramps.mix(before,env.reflected(e,s.normal,s.view),row.strength,e.steps),
    };
}
fn applyLayers(input:r.Point,rows:List<Layer>,s:Geometry)->r.Point {
    var out:r.Point=input;
    for row in rows {out=layer(out,row,s);}
    return out;
}
fn original(base:r.Point,slot:u32)->r.Point {
    return if slot==0 {base} else {display.unpack(f64_from_u32(slot-1))};
}
fn painted(base:r.Point,slot:u32,m:Material,q:Geometry)->r.Point {
    if length(m.base)==0 {return base;}
    let pigment=original(base,slot);
    let ink=applyLayers(pigment,m.base,q);
    return display.repaint(base,pigment,ink);
}
fn orientation(s:Prepared,h:source.Incident,m:Material)->Geometry {
    let n=unit(h.normal,sky());
    let sun=if length(s.keys)>0 {unit(triple(light.track(s.keys,h.time)),sky())} else {m.sun};
    return Geometry{normal:n,view:unit(h.sample.view,n),sun:sun,visibility:display.clamp(h.visibility)};
}
fn facing(m:Material,rgb:r.Point,q:Geometry,view:r.Point)->r.Point {
    let front=views.shade(m.profile.facing,rgb,q.normal,q.view);
    return views.shadeDirection(m.profile.direction,front,view);
}
fn shade(s:Prepared,h:source.Incident,m:Material)->source.Shade {
    let q=orientation(s,h,m);
    let base=painted(h.sample.rgb,s.albedo.at_or(h.index,0),m,q);
    let rgb=applyLayers(base,m.lit,q);
    let result=facing(m,rgb,q,h.sample.view);
    return source.Shade{rgb:result,alpha:transmission(m.opacity,q)};
}
fn neutral()->Material {
    return Material{sun:sky(),profile:views.none(),opacity:Opacity{facing:1f64,grazing:1f64,power:3f64},base:[],lit:[]};
}
pub fn sample(s:Prepared,h:source.Incident)->Result<source.Shade,String> {
    if h.slot==0 || h.slot>length(s.materials) {return Err("No live material at the selected surface");}
    return Ok(shade(s,h,s.materials.at_or(h.slot-1,neutral())));
}
pub fn select(s:Prepared,q:emitter.Request)->Result<emitter.Sample,String> {
    return source.select(s.selector,q,fn(h)=>sample(s,h),fn(h)=>None);
}

pub fn emit(s:Prepared,e:emitter.System,f:frame.Frame,dt:f64,time:f64)->Result<frame.Frame,String> {
    return emitter.update(f,e,dt,time,fn(q)=>select(s,q),fn(c)=>emitter.inherit(c.random));
}
