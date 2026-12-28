module Studio.RenderCelestialTracks;

import "std:json" as j;
import "pixel_values.ink" as v;
import "surface_palette.ink" as palette;
import "surface_look.ink" as look;
import "portauthor_document.ink" as d;
import "render_field_query.ink" as names;
import "portsky_core.ink" as kernel;
import "sky_environment.ink" as sky;
import "sky_schedule.ink" as clock;
import "splats_provenance.ink" as provenance;
import "lighting_targets.ink" as bounds;
import "rig.ink" as r;

// celestial-tracks.js. The direction, painted disk and eclipse masks are
// shared with sky_environment. A missing start/end covers every valid
// sample time, including times outside the range allowed on a key.
record Key {at:f64,ease:String,azimuth:f64,elevation:f64,radius:f64,opacity:f64,phase:f64,}
record Track {body:sky.Body,keys:List<Key>,period:f64,unwrapped:Bool,start:f64,end:f64,}
record Program {tracks:List<Track>,primarySun:String,}

fn value(m:List<j.Member>,k:String,otherwise:f64)->f64 {
    let raw=v.get(m,k);
    return if raw==j.null() {otherwise} else {v.number(raw)};
}
fn tint(m:List<j.Member>,k:String,otherwise:r.Point,active:Bool)->Result<r.Point,String> {
    let raw=v.get(m,k);
    if !active || raw==j.null() {return Ok(otherwise);}
    return match palette.literal(v.text(raw)) {
        Some(word)=>Ok(sky.rgb(word)),
        None=>Err("Celestial color needs #rrggbb"),
    };
}
fn shape(radius:f64,opacity:f64,phase:f64)->Bool {
    return bounds.range(radius,0.00005f64,kernel.pi()/3f64) && bounds.range(opacity,0f64,1f64) && bounds.range(phase,-1f64,1f64);
}
fn valid(k:Key)->Bool {
    let vertical=kernel.pi()/2f64;
    return bounds.range(k.at,-1e9f64,1e9f64) && bounds.range(k.azimuth,-1e6f64,1e6f64) &&
        bounds.range(k.elevation,-vertical,vertical) && shape(k.radius,k.opacity,k.phase) &&
        (k.ease=="smooth" || k.ease=="hold" || k.ease=="linear");
}
fn key(raw:j.Json,b:sky.Body)->Key {
    let m=v.fields(raw);
    let ease=v.get(m,"ease");
    return Key{at:v.number(v.get(m,"at")),ease:if ease==j.null() {"smooth"} else {v.text(ease)},
        azimuth:v.number(v.get(m,"azimuth")),elevation:v.number(v.get(m,"elevation")),
        radius:value(m,"radius",b.radius),opacity:value(m,"opacity",b.opacity),phase:value(m,"phase",b.phase)};
}
fn first(b:sky.Body)->Key {
    return Key{at:0f64,ease:"linear",azimuth:0f64,elevation:0f64,radius:b.radius,opacity:b.opacity,phase:b.phase};
}
fn keys(raw:List<j.Json>,b:sky.Body,period:f64)->Result<List<Key>,String> {
    if length(raw)==0 || length(raw)>2048 {return Err("A celestial track needs 1 to 2048 keys");}
    var previous:f64= -1e10f64;
    var ok:Bool=true;
    var samples:Buffer<Key>=Buffer.empty();
    for entry in raw {
        let k=key(entry,b);
        ok=ok && valid(k) && k.at>previous;
        previous=k.at;
        samples=samples.push(k);
    }
    if !ok {return Err("Celestial keys need valid positions and strictly increasing times");}
    let rows=samples.freeze();
    if period==0f64 {return Ok(rows);}
    let origin=rows.at_or(0,first(b));
    let end=origin.at+period;
    if previous>end {return Err("Celestial keys must fit within their period");}
    if previous==end {return Ok(rows);}
    return Ok(rows.concat([Key{..origin,at:end}]));
}
fn bodyValid(b:sky.Body)->Bool {
    return shape(b.radius,b.opacity,b.phase) && bounds.range(b.softness,0f64,1f64) &&
        bounds.range(b.roll,-1e6f64,1e6f64) && bounds.range(b.darkOpacity,0f64,1f64) &&
        bounds.range(b.distance,0f64,1e9f64) && bounds.range(b.glow,0f64,1f64);
}
fn body(m:List<j.Member>)->Result<sky.Body,String> {
    let id=v.text(v.get(m,"id"));
    let kind=v.text(v.get(m,"kind"));
    if !names.named(id) || (kind!="sun" && kind!="moon" && kind!="star" && kind!="eclipse") {
        return Err("A celestial body needs a name and kind");
    }
    let base=sky.body(id,kind,0f64,0f64);
    let rgb=tint(m,"color",base.tint,kind!="eclipse")?;
    let dark=tint(m,"darkColor",base.dark,kind=="moon")?;
    let halo=look.value(m,"glowRadius",0f64);
    if v.has(m,"glowRadius") && !bounds.range(halo,0.00005f64,kernel.pi()/2f64) {return Err("Invalid glow radius");}
    let distance=value(m,"distance",if kind=="eclipse" {0f64} else {base.distance});
    let q=sky.Body{..base,target:v.text(v.get(m,"target")),radius:value(m,"radius",base.radius),distance:distance,
        opacity:value(m,"opacity",1f64),phase:value(m,"phase",1f64),softness:value(m,"softness",base.softness),
        roll:value(m,"roll",0f64),darkOpacity:value(m,"darkOpacity",base.darkOpacity),
        glow:value(m,"glow",0f64),glowRadius:halo,tint:rgb,dark:dark};
    if !bodyValid(q) {return Err("Invalid celestial disk");}
    return Ok(q);
}
fn track(raw:j.Json)->Result<Track,String> {
    let m=v.fields(raw);
    let b=body(m)?;
    let period=look.value(m,"period",0f64);
    if v.has(m,"period") && !bounds.range(period,0.001f64,1e9f64) {return Err("Invalid celestial period");}
    let mode=j.lookup(m,"azimuthMode").fold(fn(x)=>v.text(x),fn(unit)=>"shortest");
    if mode!="shortest" && mode!="unwrapped" {return Err("Invalid celestial azimuth mode");}
    let start=look.value(m,"start",-1e13f64);
    let end=look.value(m,"end",1e13f64);
    if (v.has(m,"start") && !bounds.range(start,-1e9f64,1e9f64)) ||
        (v.has(m,"end") && !bounds.range(end,-1e9f64,1e9f64)) || start>=end {return Err("Invalid celestial interval");}
    let rows=keys(v.items(v.get(m,"keys")),b,period)?;
    return Ok(Track{body:b,keys:rows,period:period,unwrapped:mode=="unwrapped",start:start,end:end});
}

fn validate(tracks:List<Track>,primary:String)->Result<Program,String> {
    let ids=tracks.map(fn(a)=>a.body.id);
    let kinds=tracks.map(fn(a)=>a.body.kind);
    let targets=tracks.map(fn(a)=>a.body.target);
    let namespaced=provenance.dictionary(ids.concat(targets).concat([primary]));
    let labels=namespaced.ids;
    let n=length(ids);
    if length(labels.take(n).map_indexed(fn(i)=>fn(label)=>label==i+1).filter(fn(ok)=>!ok))>0 {
        return Err("Celestial body IDs must be unique");
    }
    let owner=labels.at_or(n*2,0);
    if primary!="" && (owner==0 || kinds.at_or(owner-1,"")!="sun") {return Err("Celestial primarySun must name a sun");}
    var ok:Bool=true;
    var i:u32=0;
    for kind in kinds {
        if kind=="eclipse" {
            let to=labels.at_or(n+i,0);
            let target=if to==0 {""} else {kinds.at_or(to-1,"")};
            ok=ok && (target=="sun" || target=="moon");
        }
        i=i+1;
    }
    if !ok {return Err("A celestial eclipse needs the ID of a target sun or moon");}
    return Ok(Program{tracks:tracks,primarySun:primary});
}
pub fn compile(raw:j.Json)->Result<Program,String> {
    let items=j.elements(d.get(raw,"bodies")).map_err(fn(error)=>"Celestial tracks need a bodies array")?;
    if length(items)>1024 {return Err("A sky can contain at most 1024 bodies");}
    let primary=v.text(d.get(raw,"primarySun"));
    if d.has(raw,"primarySun") && primary=="" {return Err("Celestial primarySun must name a sun");}
    var out:Buffer<Track>=Buffer.empty();
    var issue:String="";
    for item in items {
        if issue=="" {
            let next=track(item);
            issue=match next {Ok(t)=>"",Err(error)=>error,};
            out=match next {Ok(t)=>out.push(t),Err(error)=>out,};
        }
    }
    if issue!="" {return Err(issue);}
    return validate(out.freeze(),primary);
}
enum Source {Document(j.Json),Compiled(Program),}
fn resolve(source:Source)->Result<Option<Program>,String> {
    return match source {
        Source.Compiled(p)=>Ok(Some(p)),
        Source.Document(vv)=>document(vv),
    };
}
fn document(raw:j.Json)->Result<Option<Program>,String> {
    if raw==j.null() || raw==j.boolean(false) {return Ok(None);}
    let p=compile(raw)?;
    return Ok(Some(p));
}
pub fn settings(authored:Option<Source>,override:Option<Source>)->Result<Option<Program>,String> {
    let useBase=override==None || override==Some(Source.Document(j.boolean(true))) || override==Some(Source.Document(j.null()));
    let next=if useBase {authored} else {override};
    return next.fold(fn(source)=>resolve(source),fn(unit)=>Ok(None));
}

record Interval {time:f64,first:Key,last:Key,progress:f64,weight:f64,}
fn segment(t:Track,seconds:f64)->Interval {
    let keys=t.keys;
    let a=keys.at_or(0,first(t.body));
    let b=keys.at_or(length(keys)-1,a);
    let time=if t.period==0f64 {seconds} else {kernel.trackTime(seconds,a.at,t.period)};
    if time<=a.at || time>=b.at {
        let held=if time<=a.at {a} else {b};
        return Interval{time:time,first:held,last:held,progress:0f64,weight:0f64};
    }
    let i=clock.upper(length(keys),time,fn(index)=>keys.at_or(index,b).at);
    let start=keys.at_or(i-1,a);
    let end=keys.at_or(i,b);
    let progress=kernel.progress(time,start.at,end.at);
    let weight=if start.ease=="linear" {progress} else {if start.ease=="hold" {0f64} else {kernel.ease(progress)}};
    return Interval{time:time,first:start,last:end,progress:progress,weight:weight};
}
fn bodyAt(t:Track,seconds:f64,q:Interval)->sky.Body {
    let a=q.first;
    let b=q.last;
    let w=q.weight;
    let visible=seconds>=t.start && seconds<t.end;
    let opacity=if visible {kernel.mix(a.opacity,b.opacity,w)} else {0f64};
    return sky.Body{..t.body,azimuth:kernel.azimuth(a.azimuth,b.azimuth,w,t.unwrapped),
        elevation:kernel.mix(a.elevation,b.elevation,w),radius:kernel.mix(a.radius,b.radius,w),
        opacity:opacity,phase:kernel.mix(a.phase,b.phase,w)};
}
pub fn sample(t:Track,time:f64)->sky.Body {return bodyAt(t,time,segment(t,time));}
pub fn frame(p:Program,time:f64)->Result<sky.Celestial,String> {
    if !bounds.range(time,-1e12f64,1e12f64) {return Err("Celestial time is out of range");}
    return Ok(sky.celestials(p.tracks.map(fn(t)=>sample(t,time)),p.primarySun));
}
// The light pass does not paint stars or moons. Keep the primary disk
// and only its occulting masks, while preserving full replacement when a
// sky has suns but no primary source.
pub fn lighting(p:Program,time:f64)->Result<sky.Celestial,String> {
    if !bounds.range(time,-1e12f64,1e12f64) {return Err("Celestial time is out of range");}
    if p.primarySun=="" {
        let replaces=foldl(p.tracks,false,fn(t)=>fn(found)=>found || t.body.kind=="sun");
        return Ok(sky.Celestial{replacesSun:replaces,sun:None,layers:[]});
    }
    let relevant=p.tracks.filter(fn(t)=>t.body.id==p.primarySun || (t.body.kind=="eclipse" && t.body.target==p.primarySun));
    return Ok(sky.celestials(relevant.map(fn(t)=>sample(t,time)),p.primarySun));
}
