module Studio.RenderEffectLive;

import "std:json" as j;
import "pixel_values.ink" as v;
import "rig.ink" as r;
import "render_effect_lighting.ink" as light;
import "render_effect_finish.ink" as shine;
import "render_ring_sampler.ink" as rings;
import "render_effect_gate.ink" as gate;
import "render_field_mask.ink" as masks;
import "render_effect_projection.ink" as projection;
import "render_effect_registry.ink" as reg;
import "render_effect_surface.ink" as surface;
import "render_effect_emitter.ink" as emitter;
import "render_frame_splats.ink" as frame;
import "splats_frames.ink" as world;
import "portlens_stages.ink" as display;

// SurfaceLook.prepare and shade for a world with projected layers. Programs
// retain their original source order within the material and lit passes.
enum Mode {Static(light.Layer),Projected(projection.Program),Highlight(shine.Gloss),}
record Layer {mode:Mode,material:Bool,strength:f64,mask:Option<masks.Definition>,}
record Material {finish:light.Material,rows:List<Layer>,fields:List<String>,shape:shine.Shape,}
record Program {source:light.Prepared,materials:List<Material>,}
record Output {rgb:r.Point,alpha:f64,ink:f64,palette:List<r.Point>,}
record Cursor {pixel:Output,index:u32,unlit:Bool,}
record Capture {
    rows:List<Layer>,finish:light.Material,incident:surface.Incident,face:shine.Face,
    albedo:r.Point,footprint:f64,field:reg.Frame,
}
record Question {site:projection.Site,sample:projection.Sample,program:projection.Program,weight:f64,}
record Step {state:Cursor,pending:Option<Question>,}

fn compile(m:light.Recipe,job:light.Job,c:reg.Registry)->Result<Mode,String> {
    let keys=job.fields.filter(fn(key)=>key.key!="mask");
    if v.has(keys,"drive") {return Err("Driven highlights require a supplied shader");}
    let t=v.text(v.get(keys,"type"));
    if shine.supported(t) {
        let g=shine.prepare(keys,m.palette,m.steps)?;
        return Ok(Mode.Highlight(g));
    }
    if t!="projected" {
        let standard=light.staticLayer(light.Job{..job,fields:keys},m)?;
        return Ok(Mode.Static(standard));
    }
    let p=projection.prepare(keys,m.palette,c)?;
    return Ok(Mode.Projected(p));
}
fn entry(m:light.Recipe,job:light.Job,c:reg.Registry)->Result<Layer,String> {
    let mode=compile(m,job,c)?;
    let mask=gate.prepare(v.get(job.fields,"mask"),c)?;
    return Ok(Layer{mode:mode,strength:job.strength,material:job.material,mask:mask});
}
fn ordered(m:light.Recipe,c:reg.Registry)->Result<List<Layer>,String> {
    var done:Result<List<Layer>,String>=Ok([]);
    for job in m.jobs {
        done=match done {
            Err(reason)=>Err(reason),
            Ok(prior)=>match entry(m,job,c) {
                Err(reason)=>Err(reason),
                Ok(layer)=>Ok(prior.concat([layer])),
            },
        };
    }
    let rows=done?;
    return Ok(rows.filter(fn(row)=>row.material).concat(rows.filter(fn(row)=>!row.material)));
}
fn fieldName(m:Mode)->String {
    return match m {Mode.Static(q)=>"",Mode.Projected(p)=>p.channels.source,Mode.Highlight(h)=>"",};
}
pub fn material(b:light.Binding,settings:light.Scene,c:reg.Registry)->Result<Material,String> {
    let m=light.recipe(b,settings)?;
    let rows=ordered(m,c)?;
    let shape=shine.shape(b.surface.settings)?;
    let guards=rows.map(fn(row)=>row.mask.fold(fn(d)=>d.name,fn(e)=>""));
    let fields=rows.map(fn(row)=>fieldName(row.mode)).concat(guards).filter(fn(name)=>name!="");
    return Ok(Material{finish:m.surface,rows:rows,fields:fields,shape:shape});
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

// Bind the current KIT.ripple.field normal to an existing live material.
// Keep the original finish and draw order across add/remove/prune/clear.
pub fn withRings(p:Program,slot:u32,n:rings.Normal)->Result<Program,String> {
    if slot==0 || slot>length(p.materials) {return Err("No live material at the selected surface");}
    let fallback=Material{finish:light.neutral(),shape:shine.flat(),rows:[],fields:[]};
    let old=p.materials.at_or(slot-1,fallback);
    let bump=shine.Bump{..old.shape.bump,ring:Some(n)};
    let nextMaterial=Material{..old,shape:shine.Shape{..old.shape,bump:bump}};
    return Ok(Program{..p,materials:p.materials.take(slot-1).concat([nextMaterial]).concat(p.materials.drop(slot))});
}
pub fn snapshot(m:Material,s:light.Prepared,h:surface.Incident,c:reg.Registry,footprint:f64)->Result<Capture,String> {
    let exposure=reg.capture(c,m.fields,h.time)?;
    let albedo=light.original(h.sample.rgb,s.albedo.at_or(h.index,0));
    let axis=light.orientation(s,h,m.finish);
    let face=shine.orient(m.shape,axis,h.local,h.time,footprint);
    return Ok(Capture{rows:m.rows,finish:m.finish,incident:h,face:face,albedo:albedo,footprint:footprint,field:exposure});
}
pub fn capture(p:Program,h:surface.Incident,c:reg.Registry)->Result<Capture,String> {
    if h.slot==0 || h.slot>length(p.materials) {return Err("No projected material at the selected surface");}
    let fallback=Material{finish:light.neutral(),shape:shine.flat(),rows:[],fields:[]};
    return snapshot(p.materials.at_or(h.slot-1,fallback),p.source,h,c,0f64);
}
pub fn start(f:Capture)->Cursor {
    let unlit=foldl(f.rows,false,fn(q)=>fn(on)=>on || q.material);
    let rgb=if unlit {f.albedo} else {f.incident.sample.rgb};
    let alpha=light.transmission(f.finish.opacity,f.face.axis);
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
    let glint=r.max(p.ink,r.sat(q.weight*ink.glint));
    let palette=if !s.unlit && w>=0.5f64 {q.program.paint.palette} else {p.palette};
    return Cursor{..s,index:s.index+1,pixel:Output{rgb:rgb,alpha:alpha,ink:glint,palette:palette}};
}
fn next(s:Cursor)->Step {return Step{state:s,pending:None};}
fn staticPaint(f:Capture,s:Cursor,row:light.Layer)->Step {
    let c=light.layer(s.pixel.rgb,row,f.face.axis);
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
fn highlight(f:Capture,s:Cursor,g:shine.Gloss,w:f64)->Step {
    let rgb=shine.apply(g,f.face,s.pixel.rgb,w);
    return next(Cursor{..s,index:s.index+1,pixel:Output{..s.pixel,rgb:rgb}});
}
fn dispatch(f:Capture,s:Cursor,row:Layer)->Result<Step,String> {
    let prepared=if row.material {s} else {relight(f,s)};
    let coverage=gate.weight(row.mask,f.incident,f.field)?;
    let w=row.strength*coverage;
    if w==0f64 {return Ok(next(Cursor{..prepared,index:prepared.index+1}));}
    return match row.mode {
        Mode.Static(standard)=>Ok(staticPaint(f,prepared,light.Layer{..standard,strength:w})),
        Mode.Projected(p)=>ask(f,prepared,p,w),
        Mode.Highlight(g)=>Ok(highlight(f,prepared,g,w)),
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
    let rgb=light.facing(f.finish,lit.pixel.rgb,f.face.axis,f.incident.sample.view);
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
