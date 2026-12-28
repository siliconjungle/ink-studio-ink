module Studio.SceneCameraImpulses;
import "animation_camera.ink" as waves;
import "animation_events.ink" as events;
import "portlens_core.ink" as core;
import "portlens_frames.ink" as frames;
import "rig.ink" as r;
import "geometry_math.ink" as m;

// Named, fully resolved authoring rows. Keep insertion order in snapshots
// and cache the time/ID order separately for deterministic summation.
record Settings {seed:u32,translationLimit:f64,rotationLimit:f64,maxImpulses:u32,}
record Event {id:String,value:waves.Impulse,}
record Layer {id:String,value:waves.Handheld,}
record Save {settings:Settings,clock:waves.Clock,serial:f64,impulses:List<Event>,handheld:List<Layer>,}
record Engine {initial:Save,current:Save,impulses:List<Event>,handheld:List<Layer>,}
record Sample {time:f64,motion:waves.Frame,active:List<String>,pending:List<String>,}
record Turn {state:Engine,result:Sample,}
pub fn defaults()->Settings {return Settings{seed:1,translationLimit:1f64,rotationLimit:0.35f64,maxImpulses:256};}
pub fn event(seed:u32,id:String,time:f64,duration:f64)->Event {
    let falloff=waves.Falloff{enabled:false,inner:0f64,outer:20f64,power:2f64};
    return Event{id:id,value:waves.Impulse{time:time,duration:duration,translation:r.zero(),rotation:r.zero(),
        space:"camera",directed:false,direction:r.zero(),located:false,source:r.zero(),falloff:falloff,
        propagationSpeed:0f64,frequency:12f64,damping:7f64,attack:0.015f64,release:duration*0.2f64,
        profile:"spring",weight:1f64,seed:f64_from_u32(waves.seed_for(seed,id)),lever:r.zero(),angularGain:0f64,enabled:true}};
}
pub fn layer(seed:u32,id:String)->Layer {
    return Layer{id:id,value:waves.Handheld{time:0f64,translation:r.point(0.006f64,0.009f64,0.002f64),
        rotation:r.point(0.001f64,0.0012f64,0.0008f64),space:"camera",frequency:0.65f64,octaves:3,
        persistence:0.45f64,weight:1f64,seed:f64_from_u32(waves.seed_for(seed,id)),fadeIn:0.5f64,enabled:true}};
}
fn byte(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(n)=>n,fn(u)=>0);}
fn name(id:String)->Bool {
    let count=string_byte_len(id);
    if count==0||count>96||id=="__proto__"||id=="prototype"||id=="constructor" {return false;}
    var i:u32=0;
    var ok:Bool=true;
    while i<count&&ok limit 96 {
        let n=byte(id,i);
        ok=(n>=48&&n<=57||n>=65&&n<=90||n>=97&&n<=122||n==95||i>0&&(n==45||n==46||n==58));
        i=i+1;
    }
    return ok;
}
fn earlier(a:String,b:String)->Bool {
    var i:u32=0;
    while i<string_byte_len(a)&&i<string_byte_len(b)&&byte(a,i)==byte(b,i) limit 96 {i=i+1;}
    return byte(a,i)<byte(b,i);
}
fn order(ids:List<String>,times:List<f64>)->List<u32> {
    let sorted=events.order(times);
    var out:Buffer<u32>=Buffer.empty();
    var pos:u32=0;
    for index in sorted {
        let time=times.at_or(index,0f64);
        let id=ids.at_or(index,"");
        var at:u32=pos;
        out=out.push(index);
        var moving:Bool=true;
        while at>0&&moving limit 2048 {
            let other=out.at_or(at-1,0);
            moving=times.at_or(other,0f64)==time&&earlier(id,ids.at_or(other,""));
            if moving {out=out.set(at,other);at=at-1;}
        }
        out=out.set(at,index);
        pos=pos+1;
    }
    return out.freeze();
}
fn range(x:f64,lo:f64,hi:f64)->Bool {return x>=lo&&x<=hi;}
fn vector(p:r.Point)->Bool {return m.abs(p.x)<=1e6f64&&m.abs(p.y)<=1e6f64&&m.abs(p.z)<=1e6f64;}
fn seedOK(n:f64)->Bool {return floor(n)==n&&range(n,0f64,4294967295f64);}
fn field(e:waves.Impulse)->Bool {
    let f=e.falloff;
    if f.enabled&&(!e.located||!(f.inner>=0f64&&f.outer>f.inner&&f.outer<=1e6f64&&range(f.power,0.05f64,16f64))) {return false;}
    if e.directed&&(e.space!="impact"||!vector(e.direction)||!waves.valid_direction(e.direction)) {return false;}
    if e.space=="impact"&&!e.located&&!e.directed {return false;}
    return (!e.located||vector(e.source))&&range(e.propagationSpeed,0f64,1e6f64)&&(e.located||e.propagationSpeed==0f64)&&
        range(e.angularGain,0f64,100f64)&&vector(e.lever);
}
fn validEvent(e:waves.Impulse)->Bool {
    if !field(e)||!range(e.time,0f64,1e12f64)||!range(e.duration,0.0001f64,3600f64) {return false;}
    if !(e.space=="camera"||e.space=="world"||e.space=="impact") {return false;}
    if !(e.profile=="spring"||e.profile=="shake"||e.profile=="pulse") {return false;}
    return seedOK(e.seed)&&vector(e.translation)&&vector(e.rotation)&&range(e.frequency,0.01f64,240f64)&&
        range(e.damping,0f64,1000f64)&&range(e.attack,0f64,e.duration)&&range(e.release,1e-6f64,e.duration)&&range(e.weight,0f64,16f64);
}
fn validLayer(l:waves.Handheld)->Bool {
    return seedOK(l.seed)&&vector(l.translation)&&vector(l.rotation)&&(l.space=="camera"||l.space=="world")&&
        range(l.frequency,0.01f64,120f64)&&l.octaves>=1&&l.octaves<=5&&core.normalized(l.persistence)&&
        range(l.weight,0f64,16f64)&&range(l.time,0f64,1e12f64)&&range(l.fadeIn,0f64,60f64);
}
fn clean(e:Event)->Event {
    if !e.value.directed {return e;}
    return Event{..e,value:waves.Impulse{..e.value,direction:waves.direction(e.value.direction)}};
}
fn unique(ids:List<String>)->Bool {
    var seen:Buffer<String>=Buffer.empty();
    var ok:Bool=true;
    for id in ids {
        ok=ok&&name(id);
        var i:u32=0;
        while i<seen.len() limit 2048 {
            ok=ok&&seen.at_or(i,"")!=id;
            i=i+1;
        }
        seen=seen.push(id);
    }
    return ok;
}
fn build(base:Save,s:Save)->Result<Engine,String> {
    let config=s.settings;
    if !range(config.translationLimit,0f64,100f64)||!range(config.rotationLimit,0f64,r.pi())||
        config.maxImpulses<1||config.maxImpulses>2048||length(s.impulses)>config.maxImpulses||length(s.handheld)>32 {
        return Err("invalid limits, seed or history budget");
    }
    let ids=s.impulses.map(fn(q)=>q.id);
    let layers=s.handheld.map(fn(q)=>q.id);
    if !unique(ids)||!unique(layers) {return Err("invalid or duplicate impulse or handheld ID");}
    if !foldl(s.impulses,true,fn(e)=>fn(ok)=>ok&&validEvent(e.value)) {return Err("invalid impulse settings");}
    if !foldl(s.handheld,true,fn(l)=>fn(ok)=>ok&&validLayer(l.value)) {return Err("invalid handheld layer");}
    let effects=order(ids,s.impulses.map(fn(q)=>q.value.time));
    let grips=order(layers,s.handheld.map(fn(q)=>q.value.time));
    let empty=event(1,"",0f64,1f64);
    let idle=layer(1,"");
    return Ok(Engine{initial:base,current:s,impulses:effects.map(fn(i)=>s.impulses.at_or(i,empty)),
        handheld:grips.map(fn(i)=>s.handheld.at_or(i,idle))});
}
pub fn create(settings:Settings,impulses:List<Event>,handheld:List<Layer>)->Result<Engine,String> {
    let saved=Save{settings:settings,clock:waves.Clock{time:0f64,compensation:0f64},
        impulses:impulses.map(fn(e)=>clean(e)),handheld:handheld,serial:f64_from_u32(length(impulses))};
    if !foldl(impulses,true,fn(e)=>fn(ok)=>ok&&validEvent(e.value)) {return Err("invalid impulse settings");}
    return build(saved,saved);
}
pub fn restore(s:Engine,saved:Save)->Result<Engine,String> {
    if saved.settings!=s.initial.settings||!range(saved.clock.time,0f64,1e12f64)||
        !waves.valid_compensation(saved.clock.time,saved.clock.compensation)||!range(saved.serial,0f64,9007199254740991f64)||
        floor(saved.serial)!=saved.serial {return Err("incompatible checkpoint");}
    if !foldl(saved.impulses,true,fn(e)=>fn(ok)=>ok&&validEvent(e.value)) {return Err("invalid impulse settings");}
    return build(s.initial,Save{..saved,impulses:saved.impulses.map(fn(e)=>clean(e))});
}
pub fn reset(s:Engine)->Result<Engine,String> {return restore(s,s.initial);}
pub fn emit(s:Engine,e:Event)->Result<Engine,String> {
    if !validEvent(e.value)||s.current.serial>=9007199254740991f64 {return Err("invalid impulse or exhausted serial");}
    let next=Save{..s.current,impulses:s.current.impulses.concat([clean(e)]),serial:s.current.serial+1f64};
    return build(s.initial,next);
}
pub fn cancel(s:Engine,id:String)->Engine {
    let save=Save{..s.current,impulses:s.current.impulses.filter(fn(q)=>q.id!=id)};
    return Engine{..s,current:save,impulses:s.impulses.filter(fn(q)=>q.id!=id)};
}
pub fn clear(s:Engine)->Engine {return Engine{..s,current:Save{..s.current,impulses:[]},impulses:[]};}
pub fn prune(s:Engine,before:f64)->Result<Engine,String> {
    if !range(before,0f64,1e12f64) {return Err("invalid prune time");}
    let save=Save{..s.current,impulses:s.current.impulses.filter(fn(q)=>waves.keep(q.value,before))};
    return Ok(Engine{..s,current:save,impulses:s.impulses.filter(fn(q)=>waves.keep(q.value,before))});
}
pub fn setLayer(s:Engine,l:Layer)->Result<Engine,String> {
    let rows=s.current.handheld;
    let hasLayer=length(rows.filter(fn(q)=>q.id==l.id))>0;
    let next=if hasLayer {rows.map(fn(q)=>choose(q.id==l.id,l,q))} else {rows.concat([l])};
    return build(s.initial,Save{..s.current,handheld:next});
}
pub fn removeLayer(s:Engine,id:String)->Engine {
    let save=Save{..s.current,handheld:s.current.handheld.filter(fn(q)=>q.id!=id)};
    return Engine{..s,current:save,handheld:s.handheld.filter(fn(q)=>q.id!=id)};
}
pub fn camera(v:frames.View,aspect:f64)->waves.Camera {
    let aim=core.target(v.target,v.yaw,v.pitch,v.dist,v.fov,v.cx,v.cy,aspect);
    let pose=core.orbit(v.yaw,v.pitch,v.dist,aim);
    return waves.Camera{eye:pose.offset,axes:pose.axes};
}
pub fn sample(s:Engine,time:f64,pose:waves.Camera)->Result<Sample,String> {
    if !range(time,0f64,1e12f64)||!vector(pose.eye)||!waves.valid_basis(pose.axes) {return Err("invalid sample time or pose");}
    let cfg=s.current.settings;
    let motion=waves.sample(s.impulses.map(fn(e)=>e.value),s.handheld.map(fn(l)=>l.value),pose,time,cfg.translationLimit,cfg.rotationLimit);
    let ids=s.impulses.map(fn(e)=>e.id);
    let layers=s.handheld.map(fn(l)=>l.id);
    return Ok(Sample{time:time,motion:motion,pending:motion.pending.map(fn(p)=>ids.at_or(p.index,"")),
        active:motion.contributions.map(fn(c)=>if c.handheld {layers.at_or(c.index,"")} else {ids.at_or(c.index,"")})});
}
fn move(s:Engine,c:waves.Clock,pose:waves.Camera)->Result<Turn,String> {
    let frameAt=sample(s,c.time,pose)?;
    return Ok(Turn{state:Engine{..s,current:Save{..s.current,clock:c}},result:frameAt});
}
pub fn advance(s:Engine,dt:f64,pose:waves.Camera)->Result<Turn,String> {
    if !range(dt,0f64,1e6f64)||s.current.clock.time+dt>1e12f64 {return Err("invalid camera delta");}
    return move(s,waves.advance(s.current.clock,dt),pose);
}
pub fn seek(s:Engine,time:f64,pose:waves.Camera)->Result<Turn,String> {
    return move(s,waves.Clock{time:time,compensation:0f64},pose);
}
// None inherits the next source. An explicitly disabled source stops lookup.
record Source {engine:Option<Engine>,}
record Inputs {
    lockCamera:Bool,override:Option<Source>,world:Option<Source>,look:Option<Source>,
    impulseTime:Option<f64>,cameraTime:Option<f64>,domain:Option<f64>,time:Option<f64>,t:Option<f64>,snapshot:Option<f64>,
}
pub fn inputs()->Inputs {
    return Inputs{lockCamera:false,override:None,world:None,look:None,impulseTime:None,cameraTime:None,domain:None,time:None,t:None,snapshot:None};
}
fn first(a:Option<f64>,b:f64)->f64 {return a.fold(fn(v)=>v,fn(u)=>b);}
pub fn frame(i:Inputs,pose:waves.Camera)->Result<Option<Sample>,String> {
    if i.lockCamera {return Ok(None);}
    let source=if i.override!=None {i.override} else {if i.world!=None {i.world} else {i.look}};
    let selected:Option<Engine>=source.fold(fn(v)=>v.engine,fn(u)=>None);
    return selected.fold(fn(s)=>frameOf(s,i,pose),fn(u)=>absent());
}
fn absent()->Result<Option<Sample>,String> {return Ok(None);}
fn frameOf(s:Engine,i:Inputs,pose:waves.Camera)->Result<Option<Sample>,String> {
    let base=first(i.time,first(i.t,first(i.snapshot,s.current.clock.time)));
    let time=first(i.impulseTime,first(i.cameraTime,first(i.domain,base)));
    let q=sample(s,time,pose)?;
    return Ok(Some(q));
}
