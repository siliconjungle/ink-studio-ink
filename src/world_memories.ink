module Studio.WorldMemories;

import "portsocial_facts.ink" as facts;
import "portsocial_story.ink" as order;

// Directed observations and derived relationship axes from pu23o.
// Zero is the absent expiry or source. A recorded event always has a
// positive tick, and sequence zero is a valid event within that tick.
record Holder {kind:String,id:String,}
record Id {tick:f64,sequence:u32,}
record Effect {axis:String,delta:f64,}
record Field {name:String,shape:String,}
enum Value {Numeric(f64),Flag(Bool),Text(String),Point(List<f64>),}
record Datum {name:String,value:Value,}
record Spec {kind:String,durable:Bool,decayTicks:f64,effects:List<Effect>,schema:List<Field>,}
record Policy {types:List<Spec>,limit:u32,durableLimit:u32,axes:List<String>,}
record Action {kind:String,holder:Holder,about:Holder,data:List<Datum>,source:Id,}
record Memory {id:Id,action:Action,durable:Bool,expires:f64,}
record Ledger {fading:List<Memory>,durable:List<Memory>,expired:f64,evicted:f64,nextExpiry:f64,}
record Edit {state:Ledger,added:Bool,rejected:String,}
record Description {memory:Memory,strength:f64,effects:List<Effect>,}
record Filter {holder:Holder,about:Holder,kind:String,id:Id,limit:u32,}
record Inspection {tick:f64,records:List<Description>,matched:u32,evicted:f64,expired:f64,}
record Contributor {id:Id,kind:String,effects:List<Effect>,}
record Relationship {tick:f64,holder:Holder,about:Holder,status:String,scores:List<Effect>,contributors:List<Contributor>,}

pub fn actor(id:String)->Holder {return Holder{kind:"actor",id:id};}
pub fn nobody()->Holder {return Holder{kind:"",id:""};}
pub fn event(tick:f64,sequence:u32)->Id {return Id{tick:tick,sequence:sequence};}
pub fn absent()->Id {return event(0f64,0);}
pub fn effect(axis:String,delta:f64)->Effect {return Effect{axis:axis,delta:delta};}
pub fn fading(kind:String,ticks:f64,effects:List<Effect>)->Spec {
    return Spec{kind:kind,durable:false,decayTicks:ticks,effects:effects,schema:[]};
}
pub fn durable(kind:String,effects:List<Effect>)->Spec {
    return Spec{kind:kind,durable:true,decayTicks:0f64,effects:effects,schema:[]};
}
pub fn action(kind:String,holder:Holder,about:Holder)->Action {
    return Action{kind:kind,holder:holder,about:about,data:[],source:absent()};
}
pub fn all()->Filter {return Filter{holder:nobody(),about:nobody(),kind:"",id:absent(),limit:128};}
pub fn initial()->Ledger {return Ledger{fading:[],durable:[],expired:0f64,evicted:0f64,nextExpiry:0f64};}
fn earlier(a:Id,b:Id)->Bool {
    return facts.compare(a.tick,f64_from_u32(a.sequence),b.tick,f64_from_u32(b.sequence))<0f64;
}
fn validId(id:Id)->Bool {return facts.tick(id.tick,99999999f64) && id.sequence<=9999;}
fn byte(word:String,i:u32)->u32 {return string_byte_at(word,i).fold(fn(c)=>c,fn(unit)=>0);}
fn bytes(word:String)->List<u32> {
    let blank:Buffer<u32>=buffer_fill(string_byte_len(word),0);
    return blank.freeze().map_indexed(fn(i)=>fn(v)=>byte(word,i));
}
fn qualified(id:String)->Bool {
    let size=string_byte_len(id);
    if size==0 || size>512 {return false;}
    var parts:List<String>=[];
    var start:u32=0;
    while start<=size limit 513 {
        let end=string_find(id,"/",start).fold(fn(i)=>i,fn(unit)=>size);
        parts=parts.concat([string_slice(id,start,end).fold(fn(s)=>s,fn(unit)=>"")]);
        start=end+1;
    }
    return facts.qualified(parts,512);
}
fn validHolder(h:Holder)->Bool {return facts.holder(h.kind) && qualified(h.id);}
fn shortText(text:String)->Bool {
    let size=string_byte_len(text);
    if size<=1024 {return true;}
    if size>3072 {return false;}
    var units:u32=0;
    for b in bytes(text) {
        if b<128 || b>=192 {units=units+choose(b>=240,2,1);}
    }
    return units<=1024;
}
fn validValue(shape:String,v:Value)->Bool {
    return match v {
        Value.Numeric(n)=>if shape=="integer" {facts.integer(n)} else {shape=="number" && facts.finite(n)},
        Value.Flag(b)=>shape=="boolean",
        Value.Text(s)=>if shape=="id" {qualified(s)} else {shape=="string" && shortText(s)},
        Value.Point(p)=>shape=="point" && length(p)==3 && facts.point(p.at_or(0,0f64),p.at_or(1,0f64),p.at_or(2,0f64)),
    };
}
fn has(keys:List<String>,key:String)->Bool {
    var found:Bool=false;
    for item in keys {found=found || item==key;}
    return found;
}
fn validSchema(schema:List<Field>)->Bool {
    var names:List<String>=[];
    var ok:Bool=length(schema)<=16;
    for row in schema {
        ok=ok && facts.identifier(row.name) && !has(names,row.name) &&
            has(["number","integer","boolean","string","id","point"],row.shape);
        names=names.concat([row.name]);
    }
    return ok;
}
fn validType(spec:Spec)->Bool {
    let span=if spec.durable {spec.decayTicks==0f64} else {facts.tick(spec.decayTicks,10000000f64)};
    var ok:Bool=facts.identifier(spec.kind) && span && length(spec.effects)<=16 && validSchema(spec.schema);
    var axes:List<String>=[];
    for item in spec.effects {
        let n=item.delta;
        ok=ok && facts.identifier(item.axis) && !has(axes,item.axis) && facts.integer(n) &&
            n>= -100f64 && n<=100f64 && n!=0f64;
        axes=axes.concat([item.axis]);
    }
    return ok;
}
// KIT.world.worldMemories.compile
pub fn compile(types:List<Spec>,limit:u32,durableLimit:u32)->Result<Policy,String> {
    if length(types)==0 || length(types)>128 {return Err("World memories need 1–128 named types");}
    if limit==0 || limit>4096 || durableLimit==0 || durableLimit>4096 {return Err("World memory retention limits must be 1–4096");}
    var axes:List<String>=[];
    var kinds:List<String>=[];
    var ok:Bool=true;
    for spec in types {
        ok=ok && !has(kinds,spec.kind) && validType(spec);
        kinds=kinds.concat([spec.kind]);
        for item in spec.effects {
            if !has(axes,item.axis) {axes=axes.concat([item.axis]);}
        }
    }
    if !ok {return Err("Invalid world memory type");}
    if length(axes)>64 {return Err("World memories support up to 64 relationship axes");}
    let indices=order.orderedKeys(axes.map(fn(axis)=>bytes(axis)),[]);
    let sorted=indices.map(fn(i)=>axes.at_or(i,""));
    return Ok(Policy{types:types,limit:limit,durableLimit:durableLimit,axes:sorted});
}
fn lookup(policy:Policy,kind:String)->Spec {
    var found:Spec=fading("",0f64,[]);
    for spec in policy.types {if spec.kind==kind {found=spec;}}
    return found;
}
fn validData(schema:List<Field>,data:List<Datum>)->Bool {
    if length(schema)!=length(data) {return false;}
    var ok:Bool=true;
    for field in schema {
        let items=data.filter(fn(d)=>d.name==field.name);
        let blank=Datum{name:"",value:Value.Flag(false)};
        ok=ok && length(items)==1 && validValue(field.shape,items.at_or(0,blank).value);
    }
    return ok;
}
fn acceptable(spec:Spec,a:Action)->Bool {
    return spec.kind!="" && validHolder(a.holder) && (validHolder(a.about) || (a.about==nobody() && length(spec.effects)==0)) &&
        (a.source==absent() || validId(a.source)) && validData(spec.schema,a.data);
}
pub fn checkAction(policy:Policy,a:Action)->Bool {return acceptable(lookup(policy,a.kind),a);}
fn expiry(rows:List<Memory>)->f64 {
    var next:f64=0f64;
    for m in rows {if next==0f64 || m.expires<next {next=m.expires;}}
    return next;
}
pub fn begin(s:Ledger,tick:f64)->Ledger {
    if s.nextExpiry==0f64 || s.nextExpiry>tick {return s;}
    let live=s.fading.filter(fn(m)=>m.expires>tick);
    return Ledger{..s,fading:live,expired:s.expired+f64_from_u32(length(s.fading)-length(live)),nextExpiry:expiry(live)};
}
fn sameSource(a:Action,b:Action)->Bool {
    return a.source==b.source && a.kind==b.kind && a.holder==b.holder && a.about==b.about;
}
fn unchanged(s:Ledger,reason:String)->Edit {return Edit{state:s,added:false,rejected:reason};}
pub fn remember(policy:Policy,previous:Ledger,a:Action,id:Id)->Edit {
    let spec=lookup(policy,a.kind);
    if !acceptable(spec,a) || !facts.tick(id.tick,9007199254740991f64) || id.sequence>9999 {
        return unchanged(previous,"invalid-memory");
    }
    let s=begin(previous,id.tick);
    if a.source!=absent() {
        if !earlier(a.source,id) {return unchanged(s,"source-not-earlier");}
        let rows=if spec.durable {s.durable} else {s.fading};
        if length(rows.filter(fn(m)=>sameSource(m.action,a)))>0 {return unchanged(s,"");}
    }
    let m=Memory{id:id,action:a,durable:spec.durable,expires:choose(spec.durable,0f64,id.tick+spec.decayTicks)};
    if spec.durable {
        if length(s.durable)==policy.durableLimit {return unchanged(s,"durable-capacity");}
        return Edit{state:Ledger{..s,durable:s.durable.concat([m])},added:true,rejected:""};
    }
    let remove:u32=choose(length(s.fading)==policy.limit,1,0);
    let kept=s.fading.drop(remove).concat([m]);
    let state=Ledger{..s,fading:kept,evicted:s.evicted+f64_from_u32(remove),nextExpiry:expiry(kept)};
    return Edit{state:state,added:true,rejected:""};
}

// Both partitions are already in numeric event order. Merge them before
// applying a result limit, including same-tick records from either side.
fn ordered(s:Ledger)->List<Memory> {
    if length(s.durable)==0 {return s.fading;}
    if length(s.fading)==0 {return s.durable;}
    let fallback=Memory{id:absent(),action:action("",nobody(),nobody()),durable:false,expires:0f64};
    var i:u32=0;
    var j:u32=0;
    var merged:Buffer<Memory>=Buffer.empty();
    for unused in s.fading.concat(s.durable) {
        let a=s.fading.at_or(i,fallback);
        let b=s.durable.at_or(j,fallback);
        if j==length(s.durable) || (i<length(s.fading) && earlier(a.id,b.id)) {
            merged=merged.push(a);
            i=i+1;
        } else {
            merged=merged.push(b);
            j=j+1;
        }
    }
    return merged.freeze();
}
fn validRecord(policy:Policy,m:Memory,tick:f64,events:List<Memory>)->Bool {
    let spec=lookup(policy,m.action.kind);
    if !validId(m.id) || m.id.tick>tick || !acceptable(spec,m.action) || m.durable!=spec.durable {return false;}
    if m.action.source!=absent() && !earlier(m.action.source,m.id) {return false;}
    if m.id.tick==tick && length(events.filter(fn(e)=>e==m))==0 {return false;}
    if m.durable {return m.expires==0f64;}
    return m.expires==m.id.tick+spec.decayTicks && m.expires>tick;
}
pub fn validate(policy:Policy,s:Ledger,tick:f64,events:List<Memory>)->Bool {
    if length(s.fading)>policy.limit || length(s.durable)>policy.durableLimit || !facts.integer(s.expired) ||
        !facts.integer(s.evicted) || s.expired<0f64 || s.evicted<0f64 || s.nextExpiry!=expiry(s.fading) ||
        length(s.fading.filter(fn(m)=>m.durable))!=0 || length(s.durable.filter(fn(m)=>!m.durable))!=0 {return false;}
    var ok:Bool=true;
    var old:Id=absent();
    var sourced:List<Action>=[];
    for m in ordered(s) {
        ok=ok && earlier(old,m.id) && validRecord(policy,m,tick,events);
        if m.action.source!=absent() {
            ok=ok && length(sourced.filter(fn(a)=>sameSource(a,m.action)))==0;
            sourced=sourced.concat([m.action]);
        }
        old=m.id;
    }
    return ok;
}
fn matches(row:Memory,q:Filter)->Bool {
    let a=row.action;
    return (q.holder==nobody() || q.holder==a.holder) && (q.about==nobody() || q.about==a.about) &&
        (q.kind=="" || q.kind==a.kind) && (q.id==absent() || q.id==row.id);
}
fn decay(item:Effect,remaining:f64,life:f64)->Effect {
    let n=trunc(item.delta*remaining/life);
    return Effect{..item,delta:choose(n==0f64,0f64,n)};
}
pub fn describe(policy:Policy,row:Memory,tick:f64)->Description {
    let spec=lookup(policy,row.action.kind);
    if row.durable {return Description{memory:row,strength:100f64,effects:spec.effects};}
    let remaining=row.expires-tick;
    let effects=spec.effects.map(fn(e)=>decay(e,remaining,spec.decayTicks));
    return Description{memory:row,strength:ceil(100f64*remaining/spec.decayTicks),effects:effects};
}
// KIT.world.worldMemories.inspect
pub fn inspect(state:Ledger,policy:Policy,tick:f64,q:Filter)->Result<Inspection,String> {
    if q.limit>8192 || (q.holder!=nobody() && !validHolder(q.holder)) || (q.about!=nobody() && !validHolder(q.about)) ||
        (q.kind!="" && !facts.identifier(q.kind)) || (q.id!=absent() && !validId(q.id)) {return Err("Invalid world memory filter");}
    let rows=ordered(state).filter(fn(m)=>matches(m,q));
    let records=rows.take(q.limit).map(fn(m)=>describe(policy,m,tick));
    return Ok(Inspection{tick:tick,records:records,matched:length(rows),evicted:state.evicted,expired:state.expired});
}
pub fn score(effects:List<Effect>,axis:String)->f64 {
    var value:f64=0f64;
    for item in effects {if item.axis==axis {value=value+item.delta;}}
    return value;
}
// KIT.world.worldMemories.relationship
pub fn relationship(state:Ledger,policy:Policy,tick:f64,holder:Holder,about:Holder)->Result<Relationship,String> {
    if !validHolder(holder) || !validHolder(about) {return Err("Relationship needs a holder and counterpart");}
    var scores:List<Effect>=policy.axes.map(fn(axis)=>effect(axis,0f64));
    var contributors:Buffer<Contributor>=Buffer.empty();
    for m in ordered(state) {
        if m.action.holder==holder && m.action.about==about {
            let effects=describe(policy,m,tick).effects;
            if length(effects)>0 {
                scores=scores.map(fn(item)=>effect(item.axis,item.delta+score(effects,item.axis)));
                contributors=contributors.push(Contributor{id:m.id,kind:m.action.kind,effects:effects});
            }
        }
    }
    let inputs=contributors.freeze();
    return Ok(Relationship{tick:tick,holder:holder,about:about,status:choose(length(inputs)==0,"unknown","known"),
        scores:scores,contributors:inputs});
}
