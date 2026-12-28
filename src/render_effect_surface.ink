module Studio.RenderEffectSurface;

import "rig.ink" as r;
import "splats_frames.ink" as world;
import "splats_effects.ink" as effects;
import "render_effect_births.ink" as b;
import "render_effect_emitter.ink" as fx;
import "render_frame_splats.ink" as frame;

// KIT.splatEffects.surfaceSource, src/kit/pam-splat-effects.js. Choose
// candidates once from the one-based material lane, retaining both input
// order and duplicate indices. Geometry and alpha are read at every birth.
enum Material {All,Slot(u32),Name(String),}
record Options {
    material:Material,indices:Option<List<u32>>,eye:Option<r.Point>,
    grazing:f64,minLuma:f64,lit:Bool,attempts:u32,
}
record Source {options:Options,candidates:List<u32>,size:u32,}
record Incident {
    slot:u32,index:u32,time:f64,visibility:f64,local:r.Point,normal:r.Point,sample:effects.Surface,
}
record Shade {rgb:r.Point,alpha:f64,}
record Pick {sample:Option<Incident>,random:b.Dice,}
record Step {selection:fx.Sample,issue:Option<String>,}

pub fn defaults()->Options {
    return Options{material:Material.All,indices:None,eye:None,grazing:1f64,minLuma:0f64,lit:false,attempts:12};
}
fn slot(raw:f32)->u32 {
    return u32_from_f64(f64_from_f32(raw)).fold(fn(q)=>q,fn(unit)=>0);
}
fn accepts(index:u32,label:String,m:Material)->Bool {
    return match m {
        Material.All=>true,
        Material.Slot(id)=>id==index+1,
        Material.Name(name)=>label==name,
    };
}
// Resolve named or numbered materials once. Scanning the index now only
// reads the binding lane and a bit per material, regardless of scene size.
fn keep(out:Buffer<u32>,raw:f32,i:u32,mask:List<Bool>)->Buffer<u32> {
    let id=slot(raw);
    if id>0 && mask.at_or(id-1,false) {return out.push(i);}
    return out;
}
fn candidates(data:List<f32>,n:u32,names:List<String>,q:Options)->Result<List<u32>,String> {
    let target:Buffer<u32>=Buffer.empty();
    let mask=names.map_indexed(fn(i)=>fn(label)=>accepts(i,label,q.material));
    if q.indices==None {
        let all=repeat_until(n,target,fn(s)=>false,fn(i)=>fn(s)=>keep(s,data.at_or(i*8,0.0),i,mask));
        return Ok(all.freeze());
    }
    let rows=q.indices.fold(fn(ids)=>ids,fn(unit)=>[]);
    if foldl(rows,false,fn(i)=>fn(v)=>v || i>=n) {return Err("Surface source indices must belong to the world");}
    let limited=foldl(rows,target,fn(i)=>fn(s)=>keep(s,data.at_or(i*8,0.0),i,mask));
    return Ok(limited.freeze());
}
pub fn surfaceSource(w:world.World,names:List<String>,q:Options)->Result<Source,String> {
    let n=wrapping_shr(length(w.data),4);
    let camera=q.eye.fold(fn(p)=>frame.valid(p),fn(unit)=>true);
    if !camera || n*16!=length(w.data) || n*8>length(w.surfaceData) || q.attempts<1 || q.attempts>128 {
        return Err("A surface emitter needs baked surface normals and a bounded selector");
    }
    if !frame.channel(q.grazing) {return Err("Grazing threshold is out of range");}
    if !frame.channel(q.minLuma) {return Err("Luminance threshold is out of range");}
    let ids=candidates(w.surfaceData,n,names,q)?;
    if length(ids)==0 {return Err("Surface emitter selected no splats");}
    return Ok(Source{options:q,candidates:ids,size:n});
}
// Resolve a moving eye at the birth time, before starting the attempt loop.
pub fn camera(s:Source,eye:Option<r.Point>)->Source {
    return Source{..s,options:Options{..s.options,eye:eye}};
}
fn incident(w:world.World,i:u32,time:f64,q:Options)->Option<Incident> {
    let a=i*16;
    let data=w.data;
    if world.value(data,a+3)<=0f64 {return None;}
    let local=world.triple(data,a);
    let normal=world.triple(w.surfaceData,i*8+1);
    let eye=q.eye.fold(fn(p)=>p,fn(unit)=>r.zero());
    let posed=effects.surface(local,normal,world.value(data,a+11),world.value(data,a+13),
        time,q.eye!=None,eye,q.grazing,world.value(data,a+7));
    if !posed.visible {return None;}
    return Some(Incident{slot:slot(w.surfaceData.at_or(i*8,0.0)),index:i,time:time,visibility:world.value(w.surfaceData,i*8+4),
        local:local,normal:normal,sample:posed});
}
fn attempt(s:Source,q:fx.Request,random:b.Dice)->Pick {
    let a=b.draw(random);
    let choice=effects.pick(a.value,f64_from_u32(length(s.candidates)));
    let index=u32_from_f64(choice).fold(fn(i)=>i,fn(unit)=>0);
    let i=s.candidates.at_or(index,0);
    return Pick{random:a.next,sample:incident(q.scene,i,q.birth,s.options)};
}
fn miss(random:b.Dice)->Step {
    return Step{selection:fx.Sample{hit:None,random:random},issue:None};
}
fn failed(random:b.Dice,why:String)->Step {return Step{..miss(random),issue:Some(why)};}
fn accept(sample:Incident,c:Shade,limit:f64,random:b.Dice)->Step {
    let luma=effects.luma(c.rgb);
    if c.alpha<=0f64 || luma<limit {return miss(random);}
    let h=fx.Hit{position:sample.sample.position,normal:Some(sample.sample.normal),rgb:Some(c.rgb),
        index:sample.index,time:sample.time,luma:luma};
    return Step{selection:fx.Sample{hit:Some(h),random:random},issue:None};
}
fn filterShade(hit:Incident,shade:Result<Shade,String>,limit:f64,random:b.Dice)->Step {
    return match shade {
        Ok(color)=>accept(hit,color,limit,random),
        Err(why)=>failed(random,why),
    };
}
fn weight(s:Step,probability:Option<f64>)->Step {
    if probability==None {return s;}
    let p=probability.fold(fn(v)=>v,fn(unit)=>0f64);
    if !is_finite(p) {return failed(s.selection.random,"Surface source weights must be finite");}
    let trial=b.draw(s.selection.random);
    if !effects.accepts(trial.value,p) {return miss(trial.next);}
    return Step{..s,selection:fx.Sample{..s.selection,random:trial.next}};
}
fn unlit(hit:Incident)->Result<Shade,String> {return Ok(Shade{rgb:hit.sample.rgb,alpha:1f64});}
fn evaluate(q:Options,p:Pick,shade:fn(Incident)->Result<Shade,String>,bias:fn(fx.Hit)->Option<f64>)->Step {
    let result=match p.sample {
        Some(h)=>filterShade(h,if q.lit {shade(h)} else {unlit(h)},q.minLuma,p.random),
        None=>miss(p.random),
    };
    return match result.selection.hit {Some(h)=>weight(result,bias(h)),None=>result,};
}
fn finish(s:Step)->Result<fx.Sample,String> {
    return match s.issue {Some(msg)=>Err(msg),None=>Ok(s.selection),};
}
fn complete(s:Step)->Bool {return s.issue!=None || s.selection.hit!=None;}
pub fn select(s:Source,q:fx.Request,shade:fn(Incident)->Result<Shade,String>,bias:fn(fx.Hit)->Option<f64>)->Result<fx.Sample,String> {
    if s.size*16>length(q.scene.data) || s.size*8>length(q.scene.surfaceData) {return Err("Missing live surface positions or normals");}
    let result=repeat_until(s.options.attempts,miss(q.random),fn(step)=>complete(step),
        fn(i)=>fn(step)=>evaluate(s.options,attempt(s,q,step.selection.random),shade,bias));
    return finish(result);
}
pub fn raw(s:Source,q:fx.Request)->Result<fx.Sample,String> {
    if s.options.lit {return Err("A lit source needs a prepared material");}
    return select(s,q,fn(h)=>unlit(h),fn(h)=>None);
}
