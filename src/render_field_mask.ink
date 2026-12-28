module Studio.RenderFieldMask;

import "render_stage_masks.ink" as masks;
import "render_effect_context.ink" as bank;
import "render_effect_field.ink" as field;
import "splats_effects.ink" as fx;
import "rig.ink" as r;

// The draw path binds a channel once at time zero. For seekable mask
// callers, splat-effects.js coordinates() reads no provider until a UV
// exists, then shares that channel until time or field revision changes.
record Definition {
    name:String,channel:String,projection:masks.Projection,world:Bool,
    lo:f64,hi:f64,mode:u32,invert:Bool,
}
record Location {position:Option<r.Point>,world:Option<r.Point>,time:f64,}
record Frame {time:f64,revision:u32,channel:bank.Channel,}
record Reader {settings:Definition,provider:Option<bank.Provider>,previous:Option<Frame>,}
record Reading {next:Reader,coverage:f64,sampled:Bool,reused:Bool,}
record Request {point:r.Point,coords:fx.UV,time:f64,channel:String,}
pub fn definition(name:String,channel:String)->Definition {
    return Definition{name:name,channel:channel,projection:masks.xz(),world:false,
        lo:0f64,hi:1f64,mode:0,invert:false};
}
pub fn location(point:r.Point,time:f64)->Location {
    return Location{position:Some(point),world:None,time:time};
}
fn valid(d:Definition)->Bool {
    return d.name!="" && d.channel!="" && d.hi>d.lo && is_finite(d.hi-d.lo) && d.mode<=2;
}
fn named(names:List<String>,channel:String)->Bool {return field.slot(names,channel)<length(names);}
fn names(p:bank.Provider)->List<String> {
    return match p {bank.Provider.Paint(f)=>f.layer.names,bank.Provider.Deposited(volume)=>volume.names,};
}
fn accepted(d:Definition,provider:Option<bank.Provider>,validateOnly:Bool)->Result<Reader,String> {
    if !valid(d) {return Err("Invalid projected field settings");}
    if !provider.fold(fn(p)=>named(names(p),d.channel),fn(unit)=>validateOnly) {return Err("Unknown projected field or channel");}
    return Ok(Reader{settings:d,provider:provider,previous:None});
}
pub fn prepare(d:Definition,c:bank.Context,validateOnly:Bool)->Result<Reader,String> {
    var provider:Option<bank.Provider>=None;
    for row in c.entries {if row.name==d.name {provider=Some(row.provider);}}
    return accepted(d,provider,validateOnly);
}
// The immutable source is changed explicitly. Never reuse a prior
// channel across replacement, including same-time edits and clears.
pub fn replace(s:Reader,e:bank.Entry)->Result<Reader,String> {
    if e.name!=s.settings.name {return Err("Different projected field");}
    return accepted(s.settings,Some(e.provider),false);
}
fn point(d:Definition,at:Location)->Option<r.Point> {
    return if d.world && at.world!=None {at.world} else {at.position};
}
fn query(d:Definition,at:Location,uv:Option<fx.UV>)->Option<Request> {
    let p=point(d,at);
    if p==None || uv==None {return None;}
    let xyz=p.fold(fn(v)=>v,fn(unit)=>r.zero());
    let coords=uv.fold(fn(v)=>v,fn(unit)=>fx.UV{u:0f64,v:0f64});
    if !masks.finite(xyz) || !masks.validUV(coords) {return None;}
    let time=if at.time==at.time {at.time} else {0f64};
    return Some(Request{point:xyz,coords:coords,time:time,channel:d.channel});
}
fn coverage(d:Definition,value:f64)->f64 {
    if !is_finite(value) {return 0f64;}
    return fx.coverage(value,d.lo,d.hi,d.mode,d.invert);
}
fn hit(s:Reader,q:Request,channel:bank.Channel,reused:Bool)->Reading {
    let value=bank.sample(channel,q.point,q.coords);
    return Reading{next:s,coverage:coverage(s.settings,value),sampled:true,reused:reused};
}
fn capture(s:Reader,q:Request,source:bank.Provider)->Result<Reading,String> {
    let bound=bank.resolve(source,q.channel,q.time)?;
    let frame=Frame{time:q.time,revision:bound.revision,channel:bound.channel};
    let next=Reader{..s,provider:Some(bound.provider),previous:Some(frame)};
    return Ok(hit(next,q,bound.channel,bound.reused));
}
fn cold(s:Reader,q:Request)->Result<Reading,String> {
    return match s.provider {
        Some(p)=>capture(s,q,p),
        None=>Ok(Reading{next:s,coverage:coverage(s.settings,0f64),sampled:false,reused:false}),
    };
}
fn seek(s:Reader,q:Request)->Result<Reading,String> {
    return match s.previous {
        Some(f)=>if f.time==q.time {Ok(hit(s,q,f.channel,true))} else {cold(s,q)},
        None=>cold(s,q),
    };
}
pub fn mapped(s:Reader,at:Location,uv:Option<fx.UV>)->Result<Reading,String> {
    return match query(s.settings,at,uv) {
        None=>Ok(Reading{next:s,coverage:0f64,sampled:false,reused:false}),
        Some(q)=>seek(s,q),
    };
}
pub fn sample(s:Reader,at:Location)->Result<Reading,String> {
    let uv:Option<fx.UV>=point(s.settings,at).fold(fn(p)=>Some(masks.project(s.settings.projection,p)),fn(unit)=>None);
    return mapped(s,at,uv);
}
// For a host-supplied frame reader the caller owns the snapshot. Pass
// both coordinates so a planar source reads UV and a volume reads XYZ.
// A missing value on an otherwise valid projected frame is zero.
pub fn external(d:Definition,channels:List<String>,at:Location,uv:Option<fx.UV>,
    read:fn(Request)->Option<f64>)->Result<f64,String> {
    if !valid(d) || !named(channels,d.channel) {return Err("Unknown external field channel or invalid mask");}
    return match query(d,at,uv) {
        None=>Ok(0f64),
        Some(q)=>Ok(coverage(d,read(q).fold(fn(value)=>value,fn(unit)=>0f64))),
    };
}
