module Studio.RenderSplatSettings;

import "std:json" as j;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "geometry_routes.ink" as paths;
import "pixel_values.ink" as v;
import "render_shadow_art.ink" as text;
import "render_field_query.ink" as names;
import "render_effect_births.ink" as births;
import "render_splat_presets.ink" as presets;
import "splats_fields.ink" as splat;

// Typed, immutable form of one compiled pam-splat-fields entry. An authored
// group is a shallow patch over that preset, including shape kind changes.
record Field {id:String,form:presets.Form,route:Option<paths.Route>,capacity:u32,}
record Plan {fields:List<Field>,count:u32,}
enum Source {Document(j.Json),Compiled(Plan),}
fn continuation(s:String,i:u32)->u32 {return text.byte(s,i)&63;}
fn code(s:String,i:u32,out:Buffer<u32>)->Buffer<u32> {
    let lead=text.byte(s,i);
    if lead<128 {return out.push(lead);}
    if lead<192 {return out;}
    let b=continuation(s,i+1);
    if lead<224 {return out.push((lead&31)*64+b);}
    let c=continuation(s,i+2);
    if lead<240 {return out.push((lead&15)*4096+b*64+c);}
    let p=(lead&7)*262144+b*4096+c*64+continuation(s,i+3)-65536;
    return out.push(55296+wrapping_shr(p,10)).push(56320+(p&1023));
}
// P.data.hash processes UTF-16 code units, not bytes or Unicode scalars.
pub fn idSeed(id:String)->u32 {
    let buf:Buffer<u32>=Buffer.empty();
    let units=repeat_until(string_byte_len(id),buf,fn(q)=>false,fn(i)=>fn(q)=>code(id,i,q));
    return splat.idSeed(units.freeze());
}
fn between(x:f64,lo:f64,hi:f64)->Bool {return is_finite(x) && x>=lo && x<=hi;}
fn bounded(p:r.Point,lo:f64,hi:f64)->Bool {
    return between(p.x,lo,hi) && between(p.y,lo,hi) && between(p.z,lo,hi);
}
fn scalar(m:List<j.Member>,k:String,fallback:f64)->f64 {
    return if v.has(m,k) {v.number(v.get(m,k))} else {fallback};
}
fn number(m:List<j.Member>,k:String,fallback:f64,otherwise:f64)->f64 {
    if !v.has(m,k) {return fallback;}
    let raw=v.get(m,k);
    return if raw==j.null() {otherwise} else {v.number(raw)};
}
fn vector(raw:j.Json)->r.Point {
    let a=v.items(raw);
    if length(a)!=3 {return r.point(v.missing_number(),0f64,0f64);}
    return r.point(v.number(a.at_or(0,j.null())),v.number(a.at_or(1,j.null())),v.number(a.at_or(2,j.null())));
}
fn point(m:List<j.Member>,k:String,defaultValue:r.Point)->r.Point {
    return if v.has(m,k) {vector(v.get(m,k))} else {defaultValue};
}
fn offset(m:List<j.Member>,k:String,defaultValue:r.Point)->r.Point {
    if !v.has(m,k) {return defaultValue;}
    let raw=v.get(m,k);
    return if raw==j.null() {r.zero()} else {vector(raw)};
}
fn flag(raw:j.Json)->Bool {return raw==j.boolean(true) || raw==j.boolean(false);}
fn group(m:List<j.Member>,name:String)->Bool {
    return !v.has(m,name) || j.members(v.get(m,name)).fold(fn(a)=>true,fn(e)=>false);
}
fn shape(m:List<j.Member>,p:presets.Shape)->Result<presets.Shape,String> {
    let kind=j.lookup(m,"type").fold(fn(q)=>v.text(q),fn(e)=>p.kind);
    let at=point(m,"at",p.at);
    if !bounded(at,-1e5f64,1e5f64) {return Err("Invalid splat field position");}
    if kind=="box" {
        let extent=point(m,"size",p.extent);
        if !bounded(extent,0f64,1e4f64) {return Err("Invalid splat box size");}
        return Ok(presets.Shape{..p,kind:kind,at:at,extent:extent});
    }
    if kind!="path" && kind!="ribbon" {return Err("Splat field shape needs box, ribbon or path");}
    let h=scalar(m,"height",p.height);
    let d=scalar(m,"depth",p.depth);
    let t=scalar(m,"duration",p.duration);
    let loop=v.flag(m,"loop",p.loop);
    if !between(h,0f64,1e4f64) || !between(d,0f64,1e4f64) {return Err("Invalid splat height or depth");}
    if !between(t,0.001f64,1e6f64) || (v.has(m,"loop") && !flag(v.get(m,"loop"))) {return Err("Invalid splat path duration or loop flag");}
    let items=v.items(v.get(m,"points"));
    if length(items)>4096 {return Err("Expected at most 4096 splat route points");}
    let points=if v.has(m,"points") {items.map(fn(q)=>vector(q))} else {p.points};
    if length(points)<2 || !foldl(points,true,fn(vv)=>fn(ok)=>ok && bounded(vv,-1e5f64,1e5f64)) {
        return Err("Expected 2 to 4096 bounded splat route points");
    }
    return Ok(presets.Shape{..p,kind:kind,at:at,height:h,depth:d,duration:t,loop:loop,points:points});
}
fn route(s:presets.Shape)->Result<Option<paths.Route>,String> {
    if s.kind=="box" {return Ok(None);}
    let first=s.points.at_or(0,r.zero());
    let last=s.points.at_or(length(s.points)-1,r.zero());
    let join=s.kind=="path" && s.loop && g.len(r.sub(first,last))>1e-8f64;
    let points=if join {s.points.concat([first])} else {s.points};
    let line=paths.polyline(points,r.identity().y);
    if line.error!=0 {return Err("Expected a valid splat polyline");}
    return Ok(Some(line));
}
fn makeClock(m:List<j.Member>,q:births.Clock,seed:f64)->Result<births.Clock,String> {
    let start=scalar(m,"start",q.start);
    let end=scalar(m,"end",q.end);
    let rate=scalar(m,"rate",q.rate);
    let lifetime=v.items(v.get(m,"lifetime"));
    let custom=v.has(m,"lifetime");
    let lo=if custom {v.number(lifetime.at_or(0,j.null()))} else {q.low};
    let hi=if custom {v.number(lifetime.at_or(1,j.null()))} else {q.high};
    if !between(start,-1e6f64,1e6f64) || !(end>start) || (end!=q.end && !between(end,start,1e6f64)) {
        return Err("Invalid splat birth window");
    }
    if (custom && length(lifetime)!=2) || !between(lo,0.001f64,3600f64) || !between(hi,lo,3600f64) ||
        !between(rate,0.1f64,4096f64) {return Err("Invalid splat rate or lifetime");}
    if splat.capacity(rate,hi)>4096f64 {return Err("Splat field exceeds its live particle budget");}
    return Ok(births.Clock{start:start,end:end,rate:rate,low:lo,high:hi,seed:seed});
}
fn life(m:List<j.Member>,p:presets.Life,seed:f64)->Result<presets.Life,String> {
    let clock=makeClock(m,p.clock,seed)?;
    let fadeIn=scalar(m,"fadeIn",p.fadeIn);
    let fadeOut=scalar(m,"fadeOut",p.fadeOut);
    if !between(fadeIn,0f64,1f64) || !between(fadeOut,0f64,1f64) {return Err("Splat fades need fractions in [0,1]");}
    return Ok(presets.Life{clock:clock,fadeIn:fadeIn,fadeOut:fadeOut});
}
fn motion(m:List<j.Member>,p:splat.Motion)->Result<splat.Motion,String> {
    let q=splat.Motion{velocity:offset(m,"velocity",p.velocity),gravity:offset(m,"gravity",p.gravity),
        spread:offset(m,"spread",p.spread),wave:offset(m,"wave",p.wave),
        frequency:number(m,"frequency",p.frequency,0.5f64),wind:number(m,"wind",p.wind,0f64)};
    if !bounded(q.velocity,-1000f64,1000f64) || !bounded(q.gravity,-1000f64,1000f64) ||
        !bounded(q.wave,-1000f64,1000f64) || !bounded(q.spread,0f64,1000f64) ||
        !between(q.frequency,0f64,100f64) || !between(q.wind,0f64,8f64) {return Err("Invalid splat motion");}
    return Ok(q);
}
fn color(m:List<j.Member>,key:String,fallback:r.Point,otherwise:r.Point)->Result<r.Point,String> {
    if !v.has(m,key) {return Ok(fallback);}
    let raw=v.get(m,key);
    if raw==j.null() {return Ok(otherwise);}
    let c=v.word(raw,0xffffff);
    if c>0xffffff {return Err("Splat colors must be RGB integers");}
    return Ok(presets.rgb(c));
}
fn paint(m:List<j.Member>,p:splat.Style,preset:Bool)->Result<splat.Style,String> {
    let a=color(m,"color",p.from,presets.rgb(0xffffff))?;
    let b=color(m,"endColor",if preset {p.to} else {a},a)?;
    let axis=point(m,"axis",p.axis);
    if !bounded(axis,-1000f64,1000f64) || g.len(axis)<1e-8f64 {return Err("Splat stretch axis must be finite and nonzero");}
    let fixed=p.fixed || v.has(m,"axis");
    let size=number(m,"size",p.size,0.06f64);
    let stretch=number(m,"stretch",p.stretch,1f64);
    let endScale=number(m,"endScale",p.endScale,1f64);
    if !between(size,1e-4f64,100f64) || !between(stretch,1f64,32f64) || !between(endScale,0.01f64,32f64) {
        return Err("Invalid splat size, stretch or end scale");
    }
    let emissive=j.lookup(m,"emissive").fold(fn(vv)=>vv,fn(e)=>j.boolean(p.emissive));
    if emissive!=j.null() && !flag(emissive) {return Err("Expected boolean emissive flag");}
    return Ok(splat.Style{size:size,stretch:stretch,endScale:endScale,from:a,to:b,
        fixed:fixed,axis:g.unit(axis),emissive:emissive==j.boolean(true)});
}
fn style(m:List<j.Member>,p:presets.Style,preset:Bool)->Result<presets.Style,String> {
    let layer=paint(m,p.paint,preset)?;
    let opacity=number(m,"opacity",p.opacity,0.7f64);
    if !between(opacity,0f64,0.99f64) {return Err("Splat opacity out of range");}
    return Ok(presets.Style{paint:layer,opacity:opacity});
}
fn resolve(m:List<j.Member>,p:presets.Form,seed:f64)->Result<presets.Form,String> {
    if !group(m,"shape") || !group(m,"life") || !group(m,"style") || !group(m,"motion") {
        return Err("Splat field groups must be objects");
    }
    let form=shape(v.fields(v.get(m,"shape")),p.shape)?;
    let lifespan=life(v.fields(v.get(m,"life")),p.life,seed)?;
    let travel=motion(v.fields(v.get(m,"motion")),p.motion)?;
    let material=style(v.fields(v.get(m,"style")),p.style,v.has(m,"preset"))?;
    return Ok(presets.Form{shape:form,life:lifespan,motion:travel,style:material});
}
fn defaults(m:List<j.Member>)->Result<presets.Form,String> {
    if !v.has(m,"preset") {return Ok(presets.defaults());}
    return presets.named(v.text(v.get(m,"preset")));
}
fn field(raw:j.Json)->Result<Field,String> {
    let m=v.fields(raw);
    let id=v.text(v.get(m,"id"));
    if !names.named(id) {return Err("Splat fields need a nonempty id");}
    let p=defaults(m)?;
    let explicit=v.get(m,"seed");
    let seed=if explicit==j.null() {f64_from_u32(idSeed(id))} else {v.number(explicit)};
    if !between(seed,-9007199254740991f64,9007199254740991f64) || trunc(seed)!=seed {
        return Err("Splat field seed must be a safe integer");
    }
    let f=resolve(m,p,seed)?;
    let line=route(f.shape)?;
    let n=g.unsigned(splat.capacity(f.life.clock.rate,f.life.clock.high));
    return Ok(Field{id:id,form:f,route:line,capacity:n});
}
fn append(p:Plan,raw:j.Json)->Result<Plan,String> {
    let q=field(raw)?;
    if foldl(p.fields,false,fn(a)=>fn(hit)=>hit || a.id==q.id) {return Err("Splat field ids must be unique");}
    if p.count+q.capacity>16384 {return Err("Splat fields exceed the scene particle budget");}
    return Ok(Plan{count:p.count+q.capacity,fields:p.fields.concat([q])});
}
// KIT.splatFields.compile. A plan keeps validated geometry, rates and
// style. The frame writer never reparses the input or rebuilds a path.
pub fn compile(raw:j.Json)->Result<Plan,String> {
    let rows=v.get(v.fields(raw),"fields");
    let items=v.items(rows);
    if !j.elements(rows).fold(fn(q)=>true,fn(e)=>false) || length(items)>64 {
        return Err("Expected a fields array with up to 64 entries");
    }
    var state:Result<Plan,String>=Ok(Plan{fields:[],count:0});
    for item in items {
        state=match state {Ok(p)=>append(p,item),Err(why)=>Err(why),};
    }
    return state;
}
fn selected(s:Source)->Result<Option<Plan>,String> {
    return match s {
        Source.Compiled(p)=>Ok(Some(p)),
        Source.Document(raw)=>document(raw),
    };
}
fn document(raw:j.Json)->Result<Option<Plan>,String> {
    if raw==j.null() || raw==j.boolean(false) {return Ok(None);}
    let p=compile(raw)?;
    return Ok(Some(p));
}
// KIT.splatFields.settings. True selects the authored source. False disables
// it. An actual override takes precedence, even over an invalid authored file.
pub fn settings(authored:Source,override:Source)->Result<Option<Plan>,String> {
    return match override {
        Source.Compiled(p)=>Ok(Some(p)),
        Source.Document(raw)=>if raw==j.null() || raw==j.boolean(true) {selected(authored)} else {document(raw)},
    };
}
