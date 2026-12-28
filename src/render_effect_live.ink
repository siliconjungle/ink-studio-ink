module Studio.RenderEffectLive;

import "std:json" as j;
import "pixel_values.ink" as v;
import "rig.ink" as r;
import "render_effect_lighting.ink" as light;
import "render_effect_projection.ink" as projection;
import "render_effect_registry.ink" as reg;
import "render_effect_surface.ink" as surface;
import "render_effect_emitter.ink" as emitter;
import "render_frame_splats.ink" as frame;
import "splats_frames.ink" as world;
import "portlens_stages.ink" as display;

// SurfaceLook.prepare and shade for a world with projected layers. Programs
// retain their original source order within the material and lit passes.
enum Mode {Static(light.Layer),Projected(projection.Program),}
record Layer {mode:Mode,material:Bool,strength:f64,}
record Material {finish:light.Material,rows:List<Layer>,fields:List<String>,}
record Program {source:light.Prepared,materials:List<Material>,}
record Output {rgb:r.Point,alpha:f64,ink:f64,palette:List<r.Point>,}
record Cursor {pixel:Output,index:u32,unlit:Bool,}
record Capture {
    rows:List<Layer>,finish:light.Material,incident:surface.Incident,axis:light.Geometry,
    albedo:r.Point,footprint:f64,field:reg.Frame,
}
record Question {site:projection.Site,sample:projection.Sample,program:projection.Program,weight:f64,}
record Step {state:Cursor,pending:Option<Question>,}

fn compile(m:light.Recipe,job:light.Job,c:reg.Registry)->Result<Mode,String> {
    let keys=job.fields;
    let t=v.text(v.get(keys,"type"));
    if t!="projected" {
        let standard=light.staticLayer(job,m)?;
        return Ok(Mode.Static(standard));
    }
    if v.has(keys,"mask") || v.has(keys,"drive") {
        return Err("Projected layer masks and drivers need a supplied surface shader");
    }
    let p=projection.prepare(keys,m.palette,c)?;
    return Ok(Mode.Projected(p));
}
fn ordered(m:light.Recipe,c:reg.Registry)->Result<List<Layer>,String> {
    var done:Result<List<Layer>,String>=Ok([]);
    for job in m.jobs {
        done=match done {
            Err(reason)=>Err(reason),
            Ok(prior)=>match compile(m,job,c) {
                Err(reason)=>Err(reason),
                Ok(mode)=>Ok(prior.concat([Layer{mode:mode,strength:job.strength,material:job.material}])),
            },
        };
    }
    let rows=done?;
    return Ok(rows.filter(fn(row)=>row.material).concat(rows.filter(fn(row)=>!row.material)));
}
fn fieldName(m:Mode)->String {
    return match m {Mode.Static(q)=>"",Mode.Projected(p)=>p.channels.source,};
}
pub fn material(b:light.Binding,settings:light.Scene,c:reg.Registry)->Result<Material,String> {
    let m=light.recipe(b,settings)?;
    let rows=ordered(m,c)?;
    let fields=rows.map(fn(row)=>fieldName(row.mode)).filter(fn(name)=>name!="");
    return Ok(Material{finish:m.surface,rows:rows,fields:fields});
}
pub fn prepare(w:world.World,settings:light.Scene,o:surface.Options,c:reg.Registry)->Result<Program,String> {
    let selector=light.sourcePlan(w,settings,o)?;
    if !o.lit {return Ok(Program{source:selector,materials:[]});}
    var state:Result<List<Material>,String>=Ok([]);
    for b in settings.surfaces {
        state=match state {
            Err(reason)=>Err(reason),
            Ok(prior)=>match material(b,settings,c) {Ok(m)=>Ok(prior.concat([m])),Err(reason)=>Err(reason),},
        };
    }
    let materials=state?;
    return Ok(Program{source:selector,materials:materials});
}

pub fn snapshot(m:Material,s:light.Prepared,h:surface.Incident,c:reg.Registry,footprint:f64)->Result<Capture,String> {
    let exposure=reg.capture(c,m.fields,h.time)?;
    let albedo=light.original(h.sample.rgb,s.albedo.at_or(h.index,0));
    let axis=light.orientation(s,h,m.finish);
    return Ok(Capture{rows:m.rows,finish:m.finish,incident:h,axis:axis,albedo:albedo,footprint:footprint,field:exposure});
}
pub fn capture(p:Program,h:surface.Incident,c:reg.Registry)->Result<Capture,String> {
    if h.slot==0 || h.slot>length(p.materials) {return Err("No projected material at the selected surface");}
    let blank=Material{finish:light.neutral(),rows:[],fields:[]};
    return snapshot(p.materials.at_or(h.slot-1,blank),p.source,h,c,0f64);
}
pub fn start(f:Capture)->Cursor {
    let unlit=foldl(f.rows,false,fn(q)=>fn(on)=>on || q.material);
    let rgb=if unlit {f.albedo} else {f.incident.sample.rgb};
    let alpha=light.transmission(f.finish.opacity,f.axis);
    let pixel=Output{rgb:rgb,alpha:alpha,ink:0f64,palette:[]};
    return Cursor{index:0,unlit:unlit,pixel:pixel};
}
fn relight(f:Capture,s:Cursor)->Cursor {
    if !s.unlit {return s;}
    let c=display.repaint(f.incident.sample.rgb,f.albedo,s.pixel.rgb);
    return Cursor{..s,unlit:false,pixel:Output{..s.pixel,rgb:c}};
}
fn color(s:Cursor,q:Question,ink:projection.Pixel)->Cursor {
    let w=r.sat(q.weight*ink.amount);
    let p=s.pixel;
    let paint=light.Paint{rgb:ink.rgb,blend:q.program.blend};
    let rgb=light.tone(p.rgb,paint,w);
    let alpha=p.alpha*r.mix(1f64,r.sat(ink.coverage),q.weight);
    let shine=r.max(p.ink,r.sat(q.weight*ink.glint));
    let palette=if !s.unlit && w>=0.5f64 {q.program.paint.palette} else {p.palette};
    return Cursor{..s,index:s.index+1,pixel:Output{rgb:rgb,alpha:alpha,ink:shine,palette:palette}};
}
fn next(s:Cursor)->Step {return Step{state:s,pending:None};}
fn staticPaint(f:Capture,s:Cursor,row:light.Layer)->Step {
    let c=light.layer(s.pixel.rgb,row,f.axis);
    return next(Cursor{..s,index:s.index+1,pixel:Output{..s.pixel,rgb:c}});
}
fn ask(f:Capture,s:Cursor,p:projection.Program,w:f64)->Result<Step,String> {
    let shot=projection.Sample{incident:f.incident,footprint:f.footprint,base:s.pixel.rgb};
    let site=projection.request(p,shot,f.field)?;
    let q=Question{site:site,sample:shot,program:p,weight:w};
    if length(site.field.requests)>0 || projection.shader(p.paint.mode)!="" {
        return Ok(Step{state:s,pending:Some(q)});
    }
    let event=projection.event(p,shot,site,[])?;
    let pixel=projection.resolve(p,event,projection.unbound(event))?;
    return Ok(next(color(s,q,pixel)));
}
fn dispatch(f:Capture,s:Cursor,row:Layer)->Result<Step,String> {
    let prepared=if row.material {s} else {relight(f,s)};
    return match row.mode {
        Mode.Static(standard)=>Ok(staticPaint(f,prepared,standard)),
        Mode.Projected(p)=>ask(f,prepared,p,row.strength),
    };
}
fn advance(f:Capture,t:Step,i:u32,row:Layer)->Result<Step,String> {
    if t.state.index!=i || t.pending!=None {return Ok(t);}
    return dispatch(f,t.state,row);
}
// A caller-owned field or shader suspends just its own layer. The previous
// RGB, time, transform and unscaled field coordinates are part of the question.
// No earlier shader is run again when its answer is submitted.
pub fn drive(f:Capture,s:Cursor)->Result<Step,String> {
    var current:Result<Step,String>=Ok(next(s));
    var i:u32=0;
    for row in f.rows {
        current=match current {Ok(t)=>advance(f,t,i,row),Err(reason)=>Err(reason),};
        i=i+1;
    }
    return current;
}
pub fn event(q:Question,answers:List<Result<f64,String>>)->Result<projection.Event,String> {
    return projection.event(q.program,q.sample,q.site,answers);
}
pub fn respond(s:Cursor,q:Question,i:projection.Event,answer:Result<projection.Pixel,String>)->Result<Cursor,String> {
    let hit=projection.resolve(q.program,i,answer)?;
    return Ok(color(s,q,hit));
}
pub fn finish(f:Capture,s:Cursor)->Result<Output,String> {
    if s.index!=length(f.rows) {return Err("Projected surface still has unanswered layers");}
    let lit=relight(f,s);
    let rgb=light.facing(f.finish,lit.pixel.rgb,f.axis,f.incident.sample.view);
    return Ok(Output{..lit.pixel,rgb:rgb});
}
pub fn paint(f:Capture)->Result<Output,String> {
    let step=drive(f,start(f))?;
    return finish(f,step.state);
}
pub fn sample(p:Program,h:surface.Incident,c:reg.Registry)->Result<surface.Shade,String> {
    let exposure=capture(p,h,c)?;
    let hit=paint(exposure)?;
    return Ok(surface.Shade{rgb:hit.rgb,alpha:hit.alpha});
}
pub fn select(p:Program,c:reg.Registry,q:emitter.Request)->Result<emitter.Sample,String> {
    return surface.select(p.source.selector,q,fn(h)=>sample(p,h,c),fn(h)=>None);
}
pub fn emit(p:Program,c:reg.Registry,e:emitter.System,f:frame.Frame,dt:f64,time:f64)->Result<frame.Frame,String> {
    return emitter.update(f,e,dt,time,fn(q)=>select(p,c,q),fn(color)=>emitter.inherit(color.random));
}
