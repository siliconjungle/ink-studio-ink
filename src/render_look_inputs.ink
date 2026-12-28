module Studio.RenderLookInputs;

import "std:json" as json;
import "render_field_query.ink" as fields;
import "pixel_values.ink" as data;
import "portlook_core.ink" as core;

// look-inputs.js, used by render-stages.prepare. A prepared look indexes
// bindings by their position in a session. Any number of stage rules may
// refer to one binding. Paths and keyframes do not affect probe identity.
enum Origin {Time,Signal(String),Query(fields.Address),}
record Key {at:f64,value:json.Json,}
record Track {keys:List<Key>,step:Bool,}
record Driver {source:Origin,path:List<String>,track:Option<Track>,}
record Parameter {name:String,input:Driver,}
record Binding {
    strength:f64,values:List<json.Member>,control:Option<Driver>,params:List<Parameter>,
}
record Request {source:Origin,address:fields.Address,}
record Plan {time:f64,bindings:List<Binding>,requests:List<Request>,}
record Sample {request:Request,reply:fields.Reply,}
record Snapshot {time:f64,samples:List<Sample>,}
record ResultRow {strength:f64,params:List<json.Member>,controlled:Bool,}
record Session {snapshot:Snapshot,rows:List<ResultRow>,}

pub fn driver(source:Origin)->Driver {return Driver{source:source,path:[],track:None};}
pub fn key(at:f64,value:f64)->Key {return Key{at:at,value:fields.scalar(value)};}
pub fn keyed(input:Driver,keys:List<Key>,step:Bool)->Driver {
    return Driver{..input,track:Some(Track{keys:keys,step:step})};
}
pub fn binding(strength:f64,params:List<json.Member>)->Binding {
    return Binding{strength:strength,values:params,control:None,params:[]};
}
fn kind(raw:json.Json)->String {
    if json.as_number(raw).fold(fn(n)=>true,fn(e)=>false) {return "number";}
    if json.as_boolean(raw).fold(fn(n)=>true,fn(e)=>false) {return "boolean";}
    if json.as_text(raw).fold(fn(n)=>true,fn(e)=>false) {return "string";}
    if json.elements(raw).fold(fn(n)=>true,fn(e)=>false) {return "array";}
    return if fields.object(raw) {"object"} else {"null"};
}
fn matches(raw:json.Json,fallback:json.Json)->Bool {
    let name=kind(raw);
    return core.sameType(name,kind(fallback)) && (name!="number" || is_finite(data.number(raw)));
}
fn targetOk(t:fields.Target)->Bool {
    return match t {
        fields.Target.Unset=>true,
        fields.Target.Point(p)=>is_finite(p.x) && is_finite(p.y) && is_finite(p.z),
        fields.Target.Selector(v)=>fields.object(v),
    };
}
fn queryOk(a:fields.Address)->Bool {
    let lookPath=string_slice(a.field,0,5).fold(fn(s)=>s=="look/",fn(unit)=>false);
    return !lookPath && fields.named(a.field) && fields.arguments(a.args) && targetOk(a.target);
}
fn originOk(src:Origin,path:List<String>)->Bool {
    return match src {
        Origin.Time=>length(path)==0,
        Origin.Query(a)=>queryOk(a),
        Origin.Signal(port)=>fields.named(port),
    };
}
fn trackOk(t:Track,fallback:json.Json)->Bool {
    if length(t.keys)==0 || length(t.keys)>128 {return false;}
    if !t.step && kind(fallback)!="number" {return false;}
    var valid:Bool=true;
    var first:Bool=true;
    var prior:f64=0f64;
    for k in t.keys {
        valid=valid && is_finite(k.at) && (first || core.ordered(k.at,prior)) && matches(k.value,fallback);
        first=false;
        prior=k.at;
    }
    return valid;
}
pub fn validDriver(input:Driver,fallback:json.Json)->Bool {
    return originOk(input.source,input.path) && fields.pathOk(input.path,true) &&
        input.track.fold(fn(t)=>trackOk(t,fallback),fn(unit)=>true);
}
fn duplicate(names:List<String>)->Bool {
    var seen:List<String>=[];
    var repeated:Bool=false;
    for name in names {
        repeated=repeated || foldl(seen,false,fn(s)=>fn(hit)=>hit || name==s);
        seen=seen.concat([name]);
    }
    return repeated;
}
pub fn valid(b:Binding)->Bool {
    if !(b.strength>=0f64 && b.strength<=1f64) {return false;}
    if duplicate(b.values.map(fn(m)=>m.key)) || duplicate(b.params.map(fn(p)=>p.name)) {return false;}
    var valid:Bool=b.control.fold(fn(d)=>validDriver(d,json.number("1")),fn(unit)=>true);
    for p in b.params {
        let original=json.lookup(b.values,p.name);
        valid=valid && original.fold(fn(v)=>validDriver(p.input,v),fn(unit)=>false);
    }
    return valid;
}
fn signal(port:String)->fields.Address {
    let settings=json.object([json.Member{key:"port",value:json.text(port)}]);
    return fields.Address{field:"world/signal",target:fields.Target.Unset,args:Some(settings)};
}
fn append(requests:List<Request>,d:Driver)->List<Request> {
    let known=foldl(requests,false,fn(k)=>fn(hit)=>hit || k.source==d.source);
    if known {return requests;}
    return match d.source {
        Origin.Time=>requests,
        Origin.Signal(port)=>requests.concat([Request{source:d.source,address:signal(port)}]),
        Origin.Query(a)=>requests.concat([Request{source:d.source,address:a}]),
    };
}
pub fn session(time:f64,bindings:List<Binding>)->Result<Plan,String> {
    if !is_finite(time) {return Err("Look input time must be finite");}
    if !foldl(bindings,true,fn(b)=>fn(ok)=>ok && valid(b)) {return Err("Invalid look binding or key track");}
    var requests:List<Request>=[];
    for b in bindings {
        requests=b.control.fold(fn(d)=>append(requests,d),fn(unit)=>requests);
        for p in b.params {requests=append(requests,p.input);}
    }
    return Ok(Plan{time:time,bindings:bindings,requests:requests});
}
fn numeric(raw:json.Json)->f64 {
    return json.as_boolean(raw).fold(fn(b)=>if b {1f64} else {0f64},fn(e)=>data.number(raw));
}
fn interpolate(a:Key,b:Key,x:f64,step:Bool)->json.Json {
    if step || x==a.at {return a.value;}
    let ratio=core.inputWeight(x,a.at,b.at);
    return fields.scalar(core.interpolate(data.number(a.value),ratio,data.number(b.value)));
}
fn curve(t:Track,raw:json.Json,fallback:json.Json)->json.Json {
    let x=numeric(raw);
    if !is_finite(x) {return fallback;}
    let first=t.keys.at_or(0,Key{at:0f64,value:fallback});
    if x<=first.at {return first.value;}
    var i:u32=1;
    while i<length(t.keys) && x>=t.keys.at_or(i,first).at limit 128 {i=i+1;}
    let prior=t.keys.at_or(i-1,first);
    if i==length(t.keys) {return prior.value;}
    return interpolate(prior,t.keys.at_or(i,prior),x,t.step);
}
fn inputValue(d:Driver,s:Snapshot)->Option<json.Json> {
    if d.source==Origin.Time {return Some(fields.scalar(s.time));}
    var result:Option<json.Json>=None;
    for stored in s.samples {
        if stored.request.source==d.source {result=fields.read(stored.reply,d.path);}
    }
    return result;
}
fn typed(d:Driver,raw:json.Json,fallback:json.Json)->json.Json {
    return match d.track {
        Some(t)=>curve(t,raw,fallback),
        None=>if matches(raw,fallback) {raw} else {fallback},
    };
}
// Drivers are validated when preparing the session, before any probe.
pub fn sample(d:Driver,fallback:json.Json,s:Snapshot)->json.Json {
    return inputValue(d,s).fold(fn(raw)=>typed(d,raw,fallback),fn(unit)=>fallback);
}
fn parameter(raw:json.Member,params:List<Parameter>,s:Snapshot)->json.Member {
    var out:json.Json=raw.value;
    for p in params {if p.name==raw.key {out=sample(p.input,raw.value,s);}}
    return json.Member{key:raw.key,value:out};
}
fn row(b:Binding,s:Snapshot)->ResultRow {
    let strength=b.control.fold(fn(d)=>core.strength(data.number(sample(d,fields.scalar(b.strength),s))),
        fn(unit)=>b.strength);
    let params=b.values.map(fn(v)=>parameter(v,b.params,s));
    return ResultRow{strength:strength,params:params,controlled:b.control!=None};
}
fn ready(plan:Plan,samples:List<Sample>)->Session {
    let snapshot=Snapshot{time:plan.time,samples:samples};
    return Session{snapshot:snapshot,rows:plan.bindings.map(fn(b)=>row(b,snapshot))};
}
// The caller supplies one immutable query snapshot. No query is made
// for time controls, repeated addresses, or bindings without inputs.
pub fn capture(plan:Plan,probe:fn(fields.Address)->fields.Reply)->Session {
    let samples=plan.requests.map(fn(k)=>Sample{request:k,reply:probe(k.address)});
    return ready(plan,samples);
}
pub fn local(plan:Plan)->Session {
    return ready(plan,plan.requests.map(fn(k)=>Sample{request:k,reply:fields.unavailable()}));
}
