module StudioAnimationEvents;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "animation_presentation.ink" as presentation;

// A row points back into the caller's payload table. Payload objects can
// therefore keep their identity across seeks, reverse playback and repeats.
record Entry {index:u32,at:f64,}
record Lane {rows:List<Entry>,span:f64,repeat:Bool,rate:f64,reverse:Bool,}
record Emission {index:u32,time:f64,cycle:f64,}
record Window {cycles:Bool,overflow:Bool,events:List<Emission>,}

pub fn budget()->u32 {return 10000;}
pub fn valid_name(count:u32,visible:Bool,reserved:Bool)->Bool {return count<=128&&visible&&!reserved;}
pub fn response_size(count:u32)->Bool {return count>0&&count<=32;}
pub fn gain(value:f64)->Bool {return is_finite(value)&&value>=0f64;}
pub fn channel(value:f64)->Bool {return gain(value)&&value<=255f64;}
pub fn accepts_effect(name:String)->Bool {return name!="sound"&&name!="freeze"&&name!="slow";}
pub fn active(start:f64,duration:f64,end:f64)->Bool {return start+duration>end;}
pub fn legal(time:f64,duration:f64)->Bool {
    return is_finite(time)&&time>=0f64&&time<=duration;
}
fn close(a:f64,b:f64)->Bool {
    if a==b {return true;}
    if !is_finite(a)||!is_finite(b) {return false;}
    let scale=math.max(1f64,math.max(math.abs(a),math.abs(b)));
    return math.abs(a-b)<=1.7763568394002505e-15f64*scale;
}
pub fn due(time:f64,now:f64)->Bool {return time<=now||close(time,now);}
record Cursor {valid:Bool,dt:f64,next:f64,}
pub fn cursor(previous:f64,time:f64)->Cursor {
    return Cursor{valid:due(previous,time),dt:math.max(0f64,time-previous),next:math.max(previous,time)};
}
fn empty()->Entry {return Entry{index:0,at:0f64};}
fn smaller(x:u32,y:u32)->u32 {return if x<y {x} else {y};}

// Stable, iterative merge. Keep simultaneous cues in declaration order even
// when the source runs backwards. The event budget bounds the scratch list.
fn merge(input:List<Entry>,width:u32)->List<Entry> {
    let count=length(input);
    var out:Buffer<Entry>=Buffer.empty();
    var left:u32=0;
    var center:u32=0;
    var right:u32=0;
    var stop:u32=0;
    var i:u32=0;
    for entry in input {
        if i==stop {
            left=i;
            center=smaller(i+width,count);
            right=center;
            stop=smaller(center+width,count);
        }
        let a=input.at_or(left,empty());
        let b=input.at_or(right,empty());
        if left<center&&(right==stop||a.at<=b.at) {
            out=out.push(a);
            left=left+1;
        } else {
            out=out.push(b);
            right=right+1;
        }
        i=i+1;
    }
    return out.freeze();
}
fn ordered(input:List<Entry>)->List<Entry> {
    var items:List<Entry>=input;
    var width:u32=1;
    for i in 0..31 {
        if width<length(input) {
            items=merge(items,width);
            width=width+width;
        }
    }
    return items;
}
pub fn order(times:List<f64>)->List<u32> {
    let items=times.map_indexed(fn(i)=>fn(t)=>Entry{index:i,at:t});
    return ordered(items).map(fn(row)=>row.index);
}
pub fn track(times:List<f64>,duration:f64,speed:f64,loop:Bool)->Lane {
    let rate=math.abs(speed);
    let span=if rate==0f64 {math.infinity()} else {duration/rate};
    let reverse=speed<0f64;
    var rows:Buffer<Entry>=Buffer.empty();
    var index:u32=0;
    for time in times {
        let offset=if reverse {duration-time} else {time};
        if rate!=0f64||offset==0f64 {
            let at=if rate==0f64 {0f64} else {offset/rate};
            rows=rows.push(Entry{index:index,at:at});
        }
        index=index+1;
    }
    return Lane{rows:ordered(rows.freeze()),span:span,repeat:rate>0f64&&loop,rate:rate,reverse:reverse};
}
pub fn event_time(at:f64,span:f64,cycle:f64)->f64 {
    return (if cycle==0f64 {0f64} else {cycle*span})+at;
}
pub fn sample(age:f64,duration:f64,span:f64,rate:f64,reverse:Bool,loop:Bool)->f64 {
    let clock=if loop {number.remainder(age,span)} else {math.min(age,span)};
    let boundary=loop&&age>=span&&(close(age,age-clock)||close(age,age+span-clock));
    let t=math.min(duration,(if boundary {0f64} else {clock})*rate);
    return if reverse {duration-t} else {t};
}
fn collect(lane:Lane,from:f64,to:f64,cycle:f64,events:Buffer<Emission>)->Buffer<Emission> {
    var out:Buffer<Emission>=events;
    for row in lane.rows {
        let time=event_time(row.at,lane.span,cycle);
        if !due(time,from)&&due(time,to)&&out.len()<=budget() {
            out=out.push(Emission{index:row.index,time:math.min(time,to),cycle:cycle});
        }
    }
    return out;
}
pub fn between(lane:Lane,from:f64,to:f64)->Window {
    if length(lane.rows)==0||to<0f64 {return Window{cycles:false,overflow:false,events:[]};}
    let first=if lane.repeat {math.max(0f64,floor(from/lane.span)-1f64)} else {0f64};
    let last=if lane.repeat {floor(to/lane.span)+1f64} else {0f64};
    if !is_finite(last)||last>9007199254740991f64||last-first>f64_from_u32(budget()) {
        return Window{cycles:true,overflow:false,events:[]};
    }
    let count=u32_from_f64(last-first+1f64).fold(fn(n)=>n,fn(unit)=>0);
    let start:Buffer<Emission>=Buffer.empty();
    let emitted=repeat_until(count,start,fn(out)=>out.len()>budget(),
        fn(i)=>fn(out)=>collect(lane,from,to,first+f64_from_u32(i),out));
    if emitted.len()>budget() {return Window{cycles:false,overflow:true,events:[]};}
    return Window{cycles:false,overflow:false,events:emitted.freeze()};
}

// Studio identifiers count UTF-16 units. JS trim also removes NBSP, BOM
// and the Unicode space separators, but not a zero-width joiner.
fn byte(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(v)=>v,fn(e)=>0);}
fn visible(s:String,i:u32)->Bool {
    let a=byte(s,i);
    if a<128 {return !(a==32 || (a>=9 && a<=13));}
    if a<192 {return false;}
    if a>=240 {return true;}
    let b=byte(s,i+1)-128;
    if a<224 {return (a-192)*64+b!=160;}
    let v=(a-224)*4096+b*64+byte(s,i+2)-128;
    return !(v==5760 || (v>=8192 && v<=8202) || v==8232 || v==8233 || v==8239 || v==8287 || v==12288 || v==65279);
}
pub fn nonblank(s:String)->Bool {
    return repeat_until(string_byte_len(s),false,fn(v)=>v,fn(i)=>fn(v)=>visible(s,i));
}
pub fn identifier(s:String)->Bool {
    let reserved=["constructor","__defineGetter__","__defineSetter__","hasOwnProperty","__lookupGetter__","__lookupSetter__",
        "isPrototypeOf","propertyIsEnumerable","toString","valueOf","__proto__","toLocaleString"];
    return nonblank(s)&&foldl(reserved,true,fn(key)=>fn(ok)=>ok&&s!=key);
}
fn units(b:u32)->u32 {
    if b<128 {return 1;}
    if b<192 {return 0;}
    return if b>=240 {2} else {1};
}
pub fn nameOK(s:String)->Bool {
    if string_byte_len(s)>384 {return false;}
    let count:u32=repeat_until(string_byte_len(s),0,fn(n)=>n>128,fn(i)=>fn(n)=>n+units(byte(s,i)));
    return count<=128&&identifier(s);
}
fn generated(prefix:String,i:u32)->String {
    let digits=["0","1","2","3","4","5","6","7","8","9"];
    var n:u32=i;
    var out:String="";
    for j in 0..10 {
        if n>0||j==0 {
            let q=quot_or(n,10,0);
            out=string_concat(digits.at_or(n-q*10,""),out);
            n=q;
        }
    }
    return string_concat(prefix,out);
}
// payload indexes the caller's immutable data table independently of sorting.
record Named {id:Option<String>,name:String,time:f64,payload:Option<u32>,}
record Legacy {time:f64,name:String,enabled:Bool,typed:Bool,}
record Playback {rows:List<Named>,lane:Lane,duration:f64,}
record Trigger {id:String,name:String,payload:Option<u32>,sourceTime:f64,time:f64,cycle:f64,}
pub fn named(name:String,time:f64)->Named {return Named{id:None,name:name,time:time,payload:None};}
// Check exact strings inside buckets. A large authored clip should not
// rescan every earlier event for every generated ID.
fn bucket(id:String)->u32 {
    let seed:u32=2166136261;
    return repeat_until(string_byte_len(id),seed,fn(h)=>false,fn(i)=>fn(h)=>
        word_narrow_u64_to_u32(word_widen_u32_to_u64(h^byte(id,i))*16777619));
}
pub fn prepare(input:List<Named>,duration:f64)->Result<List<Named>,String> {
    if length(input)>budget()||!is_finite(duration)||duration<=0f64 {return Err("Invalid clip duration or event count");}
    var rows:Buffer<Named>=Buffer.empty();
    var ids:Map<u32,List<String>>=Map.empty();
    var ok:Bool=true;
    for row in input {
        let index=rows.len();
        let id=row.id.fold(fn(v)=>v,fn(unit)=>generated("event:",index));
        let legalId=nameOK(id);
        let key=if legalId {bucket(id)} else {0};
        let prior=ids.get_or(key,[]);
        ok=ok&&legalId&&nameOK(row.name)&&legal(row.time,duration)&&foldl(prior,true,fn(s)=>fn(unique)=>unique&&id!=s);
        rows=rows.push(Named{..row,id:Some(id)});
        ids=ids.set(key,prior.concat([id]));
    }
    if !ok {return Err("Invalid or duplicate named animation event");}
    let values=rows.freeze();
    return Ok(order(input.map(fn(x)=>x.time)).map(fn(i)=>values.at_or(i,named("",0f64))));
}
pub fn playback(input:List<Named>,cues:List<Legacy>,duration:f64,loop:Bool,mode:String,speed:f64)->Result<Playback,String> {
    if !is_finite(speed)||(mode!="clip"&&mode!="once"&&mode!="loop") {return Err("Invalid playback mode or speed");}
    let prepared=prepare(input,duration)?;
    var legacy:Buffer<Named>=Buffer.empty();
    var i:u32=0;
    for cue in cues {
        if cue.enabled&&!cue.typed&&nameOK(cue.name)&&legal(cue.time,duration) {
            legacy=legacy.push(Named{..named(cue.name,cue.time),id:Some(generated("cue:",i))});
        }
        i=i+1;
    }
    let rows=legacy.freeze().concat(prepared);
    let lane=track(rows.map(fn(v)=>v.time),duration,speed,mode=="loop"||(mode=="clip"&&loop));
    if speed!=0f64&&(!is_finite(lane.span)||lane.span<=0f64) {return Err("Playback exceeds timing precision");}
    return Ok(Playback{rows:rows,lane:lane,duration:duration});
}
pub fn timeAt(p:Playback,index:u32,cycle:f64)->Result<f64,String> {
    if !is_finite(cycle)||floor(cycle)!=cycle||math.abs(cycle)>9007199254740991f64 {return Err("Invalid event cycle");}
    if index>=length(p.lane.rows) {return Ok(math.infinity());}
    return Ok(event_time(p.lane.rows.at_or(index,empty()).at,p.lane.span,cycle));
}
fn trigger(p:Playback,e:Emission)->Trigger {
    let v=p.rows.at_or(e.index,named("",0f64));
    return Trigger{id:v.id.fold(fn(s)=>s,fn(unit)=>""),name:v.name,payload:v.payload,sourceTime:v.time,time:e.time,cycle:e.cycle};
}
pub fn triggers(p:Playback,from:f64,to:f64)->Result<List<Trigger>,String> {
    if !is_finite(from)||!is_finite(to)||to<from {return Err("Invalid event range");}
    let w=between(p.lane,from,to);
    if w.cycles||w.overflow {return Err("Event range exceeds budget");}
    return Ok(w.events.map(fn(e)=>trigger(p,e)));
}
pub fn easing(curve:String)->Bool {
    let names=["linear","smooth","step","step-start","in-quad","out-quad","in-out-quad",
        "in-cubic","out-cubic","in-out-cubic","in-sine","out-sine","in-out-sine",
        "in-expo","out-expo","in-circ","out-circ","out-back","out-elastic","out-bounce","bezier"];
    return foldl(names,false,fn(name)=>fn(hit)=>hit || name==curve);
}

record Sound {cue:String,gain:f64,contact:Option<String>,}
record Contact {contact:String,action:String,}
record Effect {
    effect:String,duration:Option<f64>,amount:Option<f64>,color:Option<List<f64>>,frequency:Option<f64>,
    rotation:Option<f64>,damping:Option<f64>,x:Option<f64>,y:Option<f64>,easing:Option<String>,seed:Option<f64>,
}
enum Response {Audio(Sound),Hold(Contact),Visual(Effect),}
record Route {name:String,items:List<Response>,}
record Bindings {routes:List<Route>,contacts:List<String>,}
pub fn sound(cue:String)->Sound {return Sound{cue:cue,gain:1f64,contact:None};}
pub fn effect(name:String)->Effect {
    return Effect{effect:name,duration:None,amount:None,color:None,frequency:None,rotation:None,damping:None,x:None,y:None,easing:None,seed:None};
}
fn effectValid(v:Effect)->Bool {
    let allowed=["sprite-flash","shake","flash","zoom","pan","fade","letterbox","impact"];
    let numbers=[v.amount,v.frequency,v.rotation,v.damping,v.x,v.y,v.seed];
    let color=v.color.fold(fn(rgb)=>length(rgb)==3&&foldl(rgb,true,fn(n)=>fn(ok)=>ok&&channel(n)),fn(unit)=>true);
    return color&&foldl(allowed,false,fn(s)=>fn(hit)=>hit||s==v.effect)&&v.duration.fold(fn(n)=>is_finite(n)&&n>0f64,fn(unit)=>true)&&
        v.easing.fold(fn(s)=>nameOK(s),fn(unit)=>true)&&foldl(numbers,true,fn(n)=>fn(ok)=>ok&&n.fold(fn(x)=>is_finite(x),fn(unit)=>true));
}
fn check(row:Response)->Bool {
    return match row {
        Response.Audio(s)=>nameOK(s.cue)&&gain(s.gain)&&s.contact.fold(fn(id)=>nameOK(id),fn(unit)=>true),
        Response.Hold(c)=>nameOK(c.contact)&&(c.action=="plant"||c.action=="release"),
        Response.Visual(v)=>effectValid(v),
    };
}
fn required(row:Response)->Option<String> {
    return match row {Response.Audio(s)=>s.contact,Response.Hold(c)=>Some(c.contact),Response.Visual(v)=>None,};
}
fn append(ids:List<String>,id:String)->List<String> {
    return if foldl(ids,false,fn(s)=>fn(hit)=>hit||s==id) {ids} else {ids.concat([id])};
}
pub fn responses(routes:List<Route>)->Result<Bindings,String> {
    var contacts:List<String>=[];
    var names:List<String>=[];
    var ok:Bool=true;
    for route in routes {
        names=append(names,route.name);
        ok=ok&&nameOK(route.name)&&response_size(length(route.items));
        for row in route.items {
            ok=ok&&check(row);
            let before=contacts;
            contacts=required(row).fold(fn(id)=>append(before,id),fn(unit)=>before);
        }
    }
    if !ok||length(names)!=length(routes) {return Err("Invalid animation event response");}
    return Ok(Bindings{routes:routes,contacts:contacts});
}
pub fn lookup(b:Bindings,name:String)->List<Response> {
    return b.routes.filter(fn(row)=>row.name==name).at_or(0,Route{name:"",items:[]}).items;
}

// Retained single-state playback. The host owns the puppet and applies
// constraints for the returned active contact IDs after sampling the pose.
record Notice {event:Trigger,response:Option<Response>,}
record LiveEffect {cue:presentation.Cue,color:List<f64>,}
record Player {
    playback:Playback,bindings:Bindings,time:f64,started:Bool,sourceTime:f64,contacts:List<String>,
    notices:List<Notice>,effects:List<LiveEffect>,view:presentation.Presentation,
}
pub fn reset(p:Playback,b:Bindings)->Player {
    return Player{playback:p,bindings:b,time:0f64,started:false,sourceTime:if p.lane.reverse {p.duration} else {0f64},
        contacts:[],notices:[],effects:[],view:presentation.present([],0f64)};
}
pub fn bind(p:Playback,b:Bindings,available:List<String>)->Result<Player,String> {
    let ok=foldl(b.contacts,true,fn(id)=>fn(v)=>v&&foldl(available,false,fn(k)=>fn(found)=>found||id==k));
    if !ok {return Err("Missing animation event contact");}
    return Ok(reset(p,b));
}
fn defaults(name:String)->List<f64> {
    if name=="sprite-flash" {return [0.18f64,0.85f64];}
    if name=="shake" {return [0.22f64,8f64];}
    if name=="flash" {return [0.18f64,0.65f64];}
    if name=="zoom" {return [0.25f64,0.12f64];}
    if name=="pan" {return [0.4f64,40f64];}
    if name=="fade" {return [0.5f64,1f64];}
    if name=="letterbox" {return [1f64,0.12f64];}
    return [0.04f64,1f64];
}
fn value(v:Option<f64>,fallback:f64)->f64 {return v.fold(fn(x)=>x,fn(unit)=>fallback);}
fn visual(v:Effect,t:f64)->LiveEffect {
    let pair=defaults(v.effect);
    let cue=presentation.Cue{kind:v.effect,time:t,duration:value(v.duration,pair.at_or(0,0f64)),amount:value(v.amount,pair.at_or(1,0f64)),
        hold:false,easing:v.easing.fold(fn(s)=>s,fn(unit)=>"out-cubic"),lightning:false,seed:value(v.seed,1f64),
        frequency:value(v.frequency,28f64),rotation:value(v.rotation,1.5f64),damping:value(v.damping,4f64),x:value(v.x,1f64),y:value(v.y,1f64)};
    let tint=if v.effect=="impact" {[17f64,20f64,37f64]} else {[255f64,227f64,173f64]};
    return LiveEffect{cue:cue,color:v.color.fold(fn(rgb)=>rgb,fn(unit)=>tint)};
}
fn hold(ids:List<String>,c:Contact)->List<String> {
    return if c.action=="plant" {append(ids,c.contact)} else {ids.filter(fn(id)=>id!=c.contact)};
}
fn addEffect(effects:Buffer<LiveEffect>,v:Effect,t:f64,end:f64)->Buffer<LiveEffect> {
    let live=visual(v,t);
    return if active(t,live.cue.duration,end) {effects.push(live)} else {effects};
}
pub fn advance(p:Player,time:f64)->Result<Player,String> {
    let dt=cursor(p.time,time);
    if !is_finite(time)||!dt.valid {return Err("Reset before playing backward");}
    let hits=triggers(p.playback,if p.started {p.time} else {-1f64},dt.next)?;
    return respond(p,dt.next,hits);
}
fn holds(ids:List<String>,row:Response)->List<String> {
    return match row {Response.Hold(c)=>hold(ids,c),Response.Audio(s)=>ids,Response.Visual(v)=>ids,};
}
fn visuals(live:Buffer<LiveEffect>,row:Response,t:f64,end:f64)->Buffer<LiveEffect> {
    return match row {Response.Visual(v)=>addEffect(live,v,t,end),Response.Audio(s)=>live,Response.Hold(c)=>live,};
}
pub fn respond(p:Player,end:f64,hits:List<Trigger>)->Result<Player,String> {
    var contacts:List<String>=p.contacts;
    var notices:Buffer<Notice>=Buffer.empty();
    var effects:Buffer<LiveEffect>=buffer(p.effects.filter(fn(v)=>active(v.cue.time,v.cue.duration,end)));
    for hit in hits {
        if notices.len()<=budget() {
            notices=notices.push(Notice{event:hit,response:None});
            for row in lookup(p.bindings,hit.name) {
                notices=notices.push(Notice{event:hit,response:Some(row)});
                contacts=holds(contacts,row);
                effects=visuals(effects,row,hit.time,end);
            }
        }
    }
    if notices.len()>budget()||effects.len()>budget() {return Err("Active response budget exceeded");}
    let live=effects.freeze();
    let lane=p.playback.lane;
    let source=sample(end,p.playback.duration,lane.span,lane.rate,lane.reverse,lane.repeat);
    return Ok(Player{..p,time:end,started:true,sourceTime:source,contacts:contacts,notices:notices.freeze(),effects:live,
        view:presentation.present(live.map(fn(v)=>v.cue),end)});
}
