module Studio.RenderEffectEmitter;

import "rig.ink" as r;
import "splats_effects.ink" as motion;
import "splats_fields.ink" as fields;
import "splats_drivers.ink" as checks;
import "splats_frames.ink" as world;
import "splat_builder.ink" as builder;
import "particle_stage.ink" as pool;
import "render_frame_splats.ink" as frames;
import "render_effect_births.ink" as b;

// src/kit/pam-splat-effects.js KIT.splatEffects.emitter. Sources can inspect
// the live scene, discard births and advance each serial's dice independently.
// Selectors return the advanced stream so their draws precede motion and size.
record Hit {
    position:r.Point,normal:Option<r.Point>,rgb:Option<r.Point>,index:u32,time:f64,luma:f64,
}
record Sample {hit:Option<Hit>,random:b.Dice,}
record Choice {color:Option<u32>,random:b.Dice,}
record Request {scene:world.World,birth:f64,serial:f64,random:b.Dice,}
record Tint {hit:Hit,random:b.Dice,}
record Options {
    clock:b.Clock,movement:motion.Emitter,
}
record System {span:pool.Pool,settings:Options,}
record Reservation {next:builder.Builder,system:System,}

pub fn hit(p:r.Point)->Hit {
    return Hit{position:p,normal:None,rgb:None,index:0,time:0f64,luma:0f64};
}
pub fn inherit(random:b.Dice)->Choice {return Choice{color:None,random:random};}
pub fn constant(index:u32,random:b.Dice)->Choice {
    return Choice{color:Some(index),random:random};
}
pub fn defaults()->Options {
    let m=motion.Emitter{drift:r.zero(),speed:0.18f64,spread:0.12f64,gravity:r.zero(),size:0.006f64,density:0.9f64};
    return Options{clock:b.defaults(),movement:m};
}
fn timing(c:b.Clock)->Bool {
    let timed=checks.finite(c.end,-1e6f64,1e6f64) || c.end==f64_from_bits(9218868437227405312);
    return timed && c.end>c.start && checks.finite(c.start,-1e6f64,1e6f64) &&
        is_finite(c.high) && c.low>0f64 && c.low<=c.high &&
        checks.finite(c.seed,-9007199254740991f64,9007199254740991f64) && floor(c.seed)==c.seed;
}
pub fn capacity(o:Options)->Result<u32,String> {
    let m=o.movement;
    if !frames.valid(m.drift) || !frames.valid(m.gravity) || !timing(o.clock) {
        return Err("An emitter needs a source, lifetime, time range and finite motion");
    }
    if !checks.finite(o.clock.rate,0.1f64,4096f64) {return Err("Emission rate is out of range");}
    if !checks.finite(m.size,1e-6f64,100f64) {return Err("Particle size is out of range");}
    if !checks.finite(m.speed,0f64,1000f64) {return Err("Particle speed is out of range");}
    if !checks.finite(m.spread,0f64,1000f64) {return Err("Particle spread is out of range");}
    if !checks.finite(m.density,0f64,8f64) {return Err("Particle density is out of range");}
    let n=fields.capacity(o.clock.rate,o.clock.high);
    if n>4096f64 {return Err("Emitter exceeds its live particle budget");}
    return Ok(u32_from_f64(n).fold(fn(v)=>v,fn(unit)=>0));
}
pub fn emitter(scene:builder.Builder,settings:Options)->Reservation {
    let reservation=match capacity(settings) {
        Ok(n)=>frames.frameSplats(scene,n),
        Err(msg)=>frames.rejected(scene,msg),
    };
    return Reservation{next:reservation.next,system:System{span:reservation.pool,settings:settings}};
}
pub fn bind(f:frames.Frame,system:System)->Result<frames.Frame,String> {
    return frames.bind(f,system.span,true);
}
record Launch {jitter:r.Point,axis:r.Point,hit:Hit,choice:Choice,}
record Velocity {v:r.Point,next:b.Dice,}
fn velocity(random:b.Dice)->Velocity {
    let x=b.draw(random);
    let y=b.draw(x.next);
    let z=b.draw(y.next);
    return Velocity{v:r.point(x.value,y.value,z.value),next:z.next};
}
fn project(o:Options,at:b.Birth,j:Launch,d:frames.Draw)->frames.Draw {
    let width=b.draw(j.choice.random);
    let q=motion.emit(o.movement,j.hit.position,j.axis,j.jitter,at.age,at.phase,width.value);
    let slot=j.choice.color.fold(fn(id)=>id,fn(unit)=>1);
    let rgb:Option<r.Point>=if j.choice.color==None {j.hit.rgb} else {None};
    let style=frames.Style{..frames.defaults(),width:q.width,density:q.density,rgb:rgb,color:slot};
    return frames.point(d,q.position,style);
}
record Selected {jitter:r.Point,axis:r.Point,tint:Tint,}
fn prepare(source:Result<Sample,String>)->Result<Option<Selected>,String> {
    let s=source?;
    if s.hit==None {return Ok(None);}
    let h=s.hit.fold(fn(item)=>item,fn(unit)=>hit(r.zero()));
    let axis=h.normal.fold(fn(p)=>p,fn(unit)=>r.point(0f64,1f64,0f64));
    if !frames.valid(h.position) || !frames.valid(axis) {
        return Err("Emitter sources return a finite position and optional normal");
    }
    let e=velocity(s.random);
    return Ok(Some(Selected{jitter:e.v,axis:axis,tint:Tint{hit:h,random:e.next}}));
}
fn launch(j:Selected,c:Choice)->Launch {
    return Launch{jitter:j.jitter,axis:j.axis,hit:j.tint.hit,choice:c};
}
record Command {at:b.Birth,particle:Result<Option<Launch>,String>,}
fn style(q:Result<Option<Selected>,String>,color:fn(Tint)->Choice)->Result<Option<Launch>,String> {
    return match q {
        Err(why)=>Err(why),
        Ok(found)=>match found {Some(j)=>Ok(Some(launch(j,color(j.tint)))),None=>Ok(None),},
    };
}
fn submit(o:Options,p:Command,d:frames.Draw)->frames.Draw {
    return match p.particle {
        Err(why)=>frames.failed(d,why),
        Ok(found)=>match found {Some(j)=>project(o,p.at,j,d),None=>d,},
    };
}
fn live(c:b.Clock,t:f64)->List<b.Birth> {
    let q=b.births(c,t);
    return b.page(q,q.first).live;
}
fn request(w:world.World,p:b.Birth)->Request {
    return Request{scene:w,birth:p.birth,serial:p.serial,random:p.random};
}
record Batch {binding:Result<frames.Binding,String>,live:List<b.Birth>,}
fn schedule(f:frames.Frame,s:System,time:f64)->Batch {
    let q=frames.binding(f,s.span);
    let rows:List<b.Birth>=match q {Ok(bound)=>live(s.settings.clock,time),Err(why)=>[],};
    return Batch{binding:q,live:rows};
}
fn draw(f:frames.Frame,s:System,batch:Batch,commands:List<Command>)->Result<frames.Frame,String> {
    let bound=batch.binding?;
    var d:frames.Draw=frames.start(f.stage,s.span);
    for p in commands {
        if d.issue==None {d=submit(s.settings,p,d);}
    }
    return frames.finish(f,bound,d);
}
pub fn update(f:frames.Frame,s:System,dt:f64,time:f64,
    source:fn(Request)->Result<Sample,String>,
    color:fn(Tint)->Choice)->Result<frames.Frame,String> {
    let bound=schedule(f,s,time);
    let batch=bound.live.map(fn(p)=>Command{at:p,
        particle:style(prepare(source(request(f.stage.scene,p))),color)});
    return draw(f,s,bound,batch);
}
