module Studio.RenderEffectRegistry;

import "render_effect_context.ink" as fields;
import "render_spatial_grade.ink" as spatial;
import "splats_effects.ink" as fx;
import "rig.ink" as r;
import "std:json" as j;

// KIT.splatEffects.context. A shader is addressed by its registered name.
// Ink callbacks are passed at evaluation, so an immutable capture contains
// only the actual field samples, shader keys and optional spatial grade.
// A caller-owned frame carries the input data for its named sampler.
// Keeping that data in the frame makes a seek independent of later edits.
record Input {name:String,channels:List<String>,volume:Bool,revision:u32,data:j.Json,}
record Read {source:Input,channel:String,position:r.Point,time:f64,}
record Registry {fields:fields.Context,shaders:List<String>,inputs:List<Input>,}
record Lane {name:String,data:fields.Channel,}
record Sheet {name:String,revision:u32,lanes:List<Lane>,}
record Frame {next:Registry,time:f64,sheets:List<Sheet>,inputs:List<Input>,reads:u32,updates:u32,}
record Value {name:String,amount:f64,}
record Pending {state:Frame,sheet:Sheet,}
pub fn empty()->Registry {return Registry{fields:fields.Context{entries:[],grade:None},shaders:[],inputs:[]};}
pub fn context(bank:fields.Context,shaders:List<String>)->Result<Registry,String> {
    let checked=fields.context(bank.entries,bank.grade)?;
    var valid:Bool=true;
    for name in shaders {valid=valid && name!="" && length(shaders.filter(fn(s)=>s==name))==1;}
    if !valid {return Err("Surface shaders need unique names");}
    return Ok(Registry{fields:checked,shaders:shaders,inputs:[]});
}
pub fn registered(c:Registry,name:String)->Bool {
    return foldl(c.shaders,false,fn(s)=>fn(found)=>found || s==name);
}
fn contains(names:List<String>,required:List<String>)->Bool {
    return foldl(required,true,fn(s)=>fn(ok)=>ok && foldl(names,false,fn(k)=>fn(found)=>found || k==s));
}
pub fn available(c:Registry,name:String,channels:List<String>)->Bool {
    if name=="" {return length(channels)==0;}
    var valid:Bool=false;
    for entry in c.fields.entries {
        if entry.name==name {
            let choices=fields.channels(entry.provider);
            valid=contains(choices,channels);
        }
    }
    for source in c.inputs {if source.name==name {valid=contains(source.channels,channels);}}
    return valid;
}
pub fn supplied(c:Registry,source:Input)->Result<Registry,String> {
    let fresh=c.inputs.filter(fn(q)=>q.name!=source.name);
    if source.name=="" || length(source.channels)==0 || length(c.fields.entries)+length(fresh)>=24 ||
        foldl(c.fields.entries,false,fn(k)=>fn(found)=>found || k.name==source.name) {
        return Err("Expected a distinct named surface field within the 24-field limit");
    }
    var unique:Bool=true;
    for k in source.channels {
        unique=unique && k!="" && length(source.channels.filter(fn(n)=>n==k))==1;
    }
    if !unique {return Err("Expected unique names for the supplied field channels");}
    return Ok(Registry{..c,inputs:fresh.concat([source])});
}
pub fn replace(c:Registry,e:fields.Entry)->Result<Registry,String> {
    let updated=fields.replace(c.fields,e)?;
    return Ok(Registry{..c,fields:updated});
}
pub fn probe(c:Registry,q:spatial.Query,prior:fn(spatial.Query)->Option<spatial.Reply>)->spatial.Probe {
    return spatial.probeWith(spatial.context(c.fields.grade),q,prior);
}
pub fn blank(c:Registry,time:f64)->Frame {return Frame{next:c,time:time,sheets:[],inputs:[],reads:0,updates:0};}
fn load(s:Pending,channel:String)->Result<Pending,String> {
    let f=s.state;
    let hit=fields.bind(f.next.fields,s.sheet.name,channel,f.time)?;
    let next=Registry{..f.next,fields:hit.next};
    let state=Frame{..f,next:next,reads:f.reads+1,updates:f.updates+choose(hit.reused,0,1)};
    let lanes=s.sheet.lanes.concat([Lane{name:channel,data:hit.channel}]);
    return Ok(Pending{state:state,sheet:Sheet{..s.sheet,lanes:lanes,revision:hit.revision}});
}
fn captureSheet(f:Frame,e:fields.Entry)->Result<Frame,String> {
    var state:Result<Pending,String>=Ok(Pending{state:f,sheet:Sheet{name:e.name,revision:0,lanes:[]}});
    for name in fields.channels(e.provider) {
        state=match state {Ok(s)=>load(s,name),Err(reason)=>Err(reason),};
    }
    let ready=state?;
    return Ok(Frame{..ready.state,sheets:f.sheets.concat([ready.sheet])});
}
// Capture each referenced field once, even when several materials share it.
// A subsequent seek uses frame.next. Older frames remain independently readable.
pub fn capture(c:Registry,names:List<String>,time:f64)->Result<Frame,String> {
    if !is_finite(time) {return Err("Expected finite surface sample time");}
    if !foldl(names,true,fn(n)=>fn(ok)=>ok && n!="" && available(c,n,[])) {return Err("Unknown projected field");}
    let selected=c.inputs.filter(fn(item)=>foldl(names,false,fn(n)=>fn(hit)=>hit || n==item.name));
    let start=blank(c,time);
    var state:Result<Frame,String>=Ok(Frame{..start,inputs:selected});
    for entry in c.fields.entries {
        if foldl(names,false,fn(n)=>fn(hit)=>hit || entry.name==n) {
            state=match state {Ok(f)=>captureSheet(f,entry),Err(reason)=>Err(reason),};
        }
    }
    return state;
}
fn sample(lane:Lane,p:r.Point,uv:fx.UV)->Value {
    return Value{name:lane.name,amount:fields.sample(lane.data,p,uv)};
}
pub fn values(f:Frame,name:String,p:r.Point,uv:fx.UV)->Result<List<Value>,String> {
    let none:List<Value>=[];
    if name=="" {return Ok(none);}
    var out:Result<List<Value>,String>=Err("Projected field missing from capture");
    for sheet in f.sheets {
        if sheet.name==name {out=Ok(sheet.lanes.map(fn(lane)=>sample(lane,p,uv)));}
    }
    return out;
}
pub fn unbound(q:Read)->Result<f64,String> {return Err("Expected a sampler for the supplied surface field");}
record Plan {answers:List<Value>,requests:List<Read>,}
fn requested(input:Input,time:f64,p:r.Point,uv:fx.UV)->Plan {
    let point=if input.volume {p} else {r.point(uv.u,uv.v,0f64)};
    let rows=input.channels.map(fn(name)=>Read{source:input,channel:name,position:point,time:time});
    return Plan{answers:[],requests:rows};
}
pub fn plan(f:Frame,name:String,p:r.Point,uv:fx.UV)->Result<Plan,String> {
    var selected:Option<Input>=None;
    for source in f.inputs {if source.name==name {selected=Some(source);}}
    return match selected {
        Some(a)=>Ok(requested(a,f.time,p,uv)),
        None=>match values(f,name,p,uv) {
            Ok(v)=>Ok(Plan{answers:v,requests:[]}),
            Err(reason)=>Err(reason),
        },
    };
}
fn collect(reads:List<Read>,answers:List<Result<f64,String>>)->Result<List<Value>,String> {
    var state:Result<List<Value>,String>=Ok([]);
    var i:u32=0;
    for row in reads {
        let reply=answers.at_or(i,Err("Missing supplied field sample"));
        state=match state {
            Err(reason)=>Err(reason),
            Ok(rows)=>match reply {
                Ok(amplitude)=>Ok(rows.concat([Value{name:row.channel,amount:amplitude}])),
                Err(reason)=>Err(reason),
            },
        };
        i=i+1;
    }
    return state;
}
pub fn answer(p:Plan,answers:List<Result<f64,String>>)->Result<List<Value>,String> {
    if length(p.requests)!=length(answers) {return Err("Expected one answer per supplied field channel");}
    if length(p.requests)==0 {return Ok(p.answers);}
    return collect(p.requests,answers);
}
pub fn at(values:List<Value>,channel:String)->f64 {
    var result:f64=0f64;
    for v in values {if v.name==channel {result=v.amount;}}
    return result;
}
