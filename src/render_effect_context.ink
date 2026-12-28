module Studio.RenderEffectContext;
import "render_effect_field.ink" as field;
import "splats_stamps.ink" as stamp;
import "splats_deposition.ink" as dep;
import "splats_effects.ink" as fx;
import "render_spatial_grade.ink" as spatial;
import "geometry_math.ink" as g;
import "rig.ink" as r;

// KIT.splatEffects.context in kit/pam-splat-effects.js. A caller can
// provide an optional surface field bank alongside the spatial grade.
// The campaign grade needs no stamp events. Custom shader callbacks
// and arbitrary query objects are outside this typed field resolver.
record Capture {time:f64,values:List<f64>,}
record Deposits {
    grid:dep.Grid,names:List<String>,events:List<dep.Event>,revision:u32,budget:u32,previous:Option<Capture>,
}
enum Provider {Paint(field.Field),Deposited(Deposits),}
record Entry {name:String,provider:Provider,}
record Context {entries:List<Entry>,grade:Option<spatial.Grade>,}
record Plane {layer:field.Layer,values:List<f64>,index:u32,}
record Volume {grid:dep.Grid,values:List<f64>,}
enum Channel {Stamped(Plane),Density(Volume),}
record Bound {next:Context,channel:Channel,revision:u32,reused:Bool,}
record Ready {provider:Provider,channel:Channel,revision:u32,reused:Bool,}

pub fn channels(p:Provider)->List<String> {
    return match p {Provider.Paint(f)=>f.layer.names,Provider.Deposited(volume)=>volume.names,};
}
pub fn paint(name:String,f:field.Field)->Entry {return Entry{name:name,provider:Provider.Paint(f)};}
pub fn context(entries:List<Entry>,grade:Option<spatial.Grade>)->Result<Context,String> {
    if length(entries)>24 {return Err("Expected at most 24 surface fields");}
    var valid:Bool=true;
    for entry in entries {valid=valid && length(entries.filter(fn(e)=>entry.name==e.name))==1;}
    if !valid {return Err("Duplicate surface field");}
    return Ok(Context{entries:entries,grade:grade});
}
record Address {index:u32,source:Option<Provider>,}
fn locate(c:Context,name:String)->Address {
    var hit:Address=Address{index:length(c.entries),source:None};
    var i:u32=0;
    for e in c.entries {
        if e.name==name {hit=Address{index:i,source:Some(e.provider)};}
        i=i+1;
    }
    return hit;
}
fn install(c:Context,i:u32,e:Entry)->Context {
    let entries=c.entries.map_indexed(fn(j)=>fn(a)=>if i==j {e} else {a});
    return Context{..c,entries:entries};
}
// Replace only the named immutable provider after stamp, stroke, or
// clear. Frames cached in every other provider remain available.
pub fn replace(c:Context,e:Entry)->Result<Context,String> {
    let i=locate(c,e.name).index;
    if i>=length(c.entries) {return Err("Unknown projected field");}
    return Ok(install(c,i,e));
}

fn dimension(a:dep.Axis)->Bool {
    let size=a.step*a.count;
    return a.count>=1f64 && a.count<=1024f64 && floor(a.count)==a.count &&
        g.abs(a.min)<=1e6f64 && g.abs(a.min+size)<=1e6f64 && size>=1e-6f64;
}
fn validGrid(a:dep.Grid,n:u32)->Bool {
    if !dimension(a.x) || !dimension(a.y) || (a.depth && !dimension(a.z)) {return false;}
    let layers=if a.depth {a.z.count} else {1f64};
    let cells=a.x.count*a.y.count*layers;
    return cells==f64_from_u32(a.size) && cells*f64_from_u32(n)<=1048576f64;
}
fn validWrite(c:dep.Channel,n:u32)->Bool {
    return c.index<n && g.abs(c.amount)<=1e6f64 && field.bounded(c.decay,0f64,1000f64) &&
        field.bounded(c.diffusion,0f64,1e6f64);
}
fn validEvent(e:dep.Event,n:u32,minSigma:f64)->Bool {
    let p=e.at;
    let okTime=e.lifetime==f64_from_bits(9218868437227405312) || field.bounded(e.lifetime,1e-6f64,2e6f64);
    return g.abs(p.x)<=1e6f64 && g.abs(p.y)<=1e6f64 && g.abs(p.z)<=1e6f64 && g.abs(e.time)<=1e6f64 &&
        is_finite(e.duration) && e.duration>0f64 && okTime && field.bounded(e.sigma,minSigma,2e6f64) &&
        length(e.writes)>0 && length(e.writes)<=n && foldl(e.writes,true,fn(a)=>fn(ok)=>ok && validWrite(a,n));
}
fn validNames(names:List<String>)->Bool {
    if length(names)<1 || length(names)>12 {return false;}
    var ok:Bool=true;
    for name in names {ok=ok && field.identifier(name) && length(names.filter(fn(v)=>v==name))==1;}
    return ok;
}
// A prepared deposition source supplies channel indices and its
// expanded events. Use z count 1 for a UV chart. A 3D field samples
// the actual point regardless of its chart projection.
pub fn deposits(name:String,a:dep.Grid,names:List<String>,events:List<dep.Event>,revision:u32,budget:u32)->Result<Entry,String> {
    if !validNames(names) || !validGrid(a,length(names)) {return Err("Invalid deposition field");}
    if length(events)>65536 || budget<1 || budget>128000000 {return Err("Invalid deposition budget");}
    let spacing=r.max(r.max(a.x.step,a.y.step),if a.depth {a.z.step} else {0f64});
    if !foldl(events,true,fn(row)=>fn(ok)=>ok && validEvent(row,length(names),0.25f64*spacing)) {
        return Err("Invalid deposition source");
    }
    let body=Deposits{grid:a,names:names,events:events,revision:revision,budget:budget,previous:None};
    return Ok(Entry{name:name,provider:Provider.Deposited(body)});
}

fn planar(f:field.Field,name:String,time:f64)->Result<Ready,String> {
    let i=field.slot(f.layer.names,name);
    if i>=length(f.layer.names) {return Err("Unknown field channel");}
    let b=field.frame(f,time)?;
    let p=Plane{layer:f.layer,values:b.image.cells,index:i};
    return Ok(Ready{provider:Provider.Paint(b.next),channel:Channel.Stamped(p),revision:f.revision,reused:b.reused});
}
fn readDeposit(d:Deposits,a:Capture,slot:u32,reused:Bool)->Ready {
    let selected=a.values.drop(slot*d.grid.size).take(d.grid.size);
    let p=Volume{grid:d.grid,values:selected};
    let provider=Provider.Deposited(Deposits{..d,previous:Some(a)});
    return Ready{provider:provider,channel:Channel.Density(p),revision:d.revision,reused:reused};
}
fn density(d:Deposits,name:String,time:f64)->Result<Ready,String> {
    let i=field.slot(d.names,name);
    if i>=length(d.names) {return Err("Unknown field channel");}
    // Each validated grid and channel set occupies at least one cell.
    let prior=d.previous.fold(fn(a)=>a,fn(unit)=>Capture{time:time,values:[]});
    if prior.time==time && length(prior.values)>0 {return Ok(readDeposit(d,prior,i,true));}
    let b=dep.capture(d.grid,d.events,time,length(d.names),f64_from_u32(d.budget));
    if b.work>f64_from_u32(d.budget) {return Err("Deposition frame work budget exceeded");}
    return Ok(readDeposit(d,Capture{time:time,values:b.values},i,false));
}
fn resolve(source:Provider,name:String,time:f64)->Result<Ready,String> {
    return match source {
        Provider.Paint(f)=>planar(f,name,time),
        Provider.Deposited(d)=>density(d,name,time),
    };
}
// Bind once per frame and channel. Sampling the resulting reader does
// not rebuild a grid, search a channel list or copy its data per point.
pub fn bind(c:Context,name:String,channel:String,time:f64)->Result<Bound,String> {
    let site=locate(c,name);
    if name=="" || site.index>=length(c.entries) {return Err("Unknown projected field");}
    if !field.bounded(time,-1e6f64,1e6f64) {return Err("Invalid field time");}
    let bound:Result<Ready,String>=match site.source {
        Some(source)=>resolve(source,channel,time),
        None=>Err("Missing projected field"),
    };
    let ready=bound?;
    let next=install(c,site.index,Entry{name:name,provider:ready.provider});
    return Ok(Bound{next:next,channel:ready.channel,revision:ready.revision,reused:ready.reused});
}
fn inside(a:dep.Axis,value:f64)->Bool {return value>=a.min && value<=a.min+a.count*a.step;}
fn read(d:Volume,p:r.Point,uv:fx.UV)->f64 {
    let a=d.grid;
    let q=if a.depth {p} else {r.point(uv.u,uv.v,a.z.min)};
    if !inside(a.x,q.x) || !inside(a.y,q.y) || (a.depth && !inside(a.z,q.z)) {return 0f64;}
    return dep.read(a,d.values,q);
}
pub fn sample(c:Channel,p:r.Point,uv:fx.UV)->f64 {
    return match c {
        Channel.Stamped(a)=>stamp.sampleChannel(a.layer.grid,a.layer.open,a.values,a.index,uv.u,uv.v),
        Channel.Density(b)=>read(b,p,uv),
    };
}
