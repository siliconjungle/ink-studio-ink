module Studio.SkySchedule;
import "sky_environment.ink" as sky;
import "portsky_core.ink" as k;
import "rig.ink" as r;
import "pixel_labels.ink" as label;

// Authored profiles may be sparse. A track owns only the channels
// in its first key, and a later track wins on those channels alone.
record Value {name:String,number:f64,rgb:Option<r.Point>,}
record Profile {id:String,values:List<Value>,}
record Key {at:f64,profile:String,ease:String,}
record Sequence {id:String,duration:f64,loop:Bool,keys:List<Key>,}
record Track {id:String,sequence:String,speed:f64,offset:f64,}
record Event {at:f64,duration:f64,profile:String,ease:String,}
record Pin {track:String,profile:String,}
record Source {defaults:List<Value>,profiles:List<Profile>,sequences:List<Sequence>,tracks:List<Track>,events:List<Event>,}
pub fn number(name:String,x:f64)->Value {return Value{name:name,number:x,rgb:None};}
pub fn paint(name:String,x:u32)->Value {return Value{name:name,number:0f64,rgb:Some(sky.rgb(x))};}
fn find(v:List<Value>,name:String)->Option<Value> {
    let none:Option<Value>=None;
    return foldl(v,none,fn(a)=>fn(old)=>if a.name==name {Some(a)} else {old});
}
pub fn scalar(v:List<Value>,name:String,fallback:f64)->f64 {
    return find(v,name).fold(fn(a)=>a.number,fn(unit)=>fallback);
}
pub fn tint(v:List<Value>,name:String,fallback:r.Point)->r.Point {
    return find(v,name).fold(fn(a)=>a.rgb.fold(fn(c)=>c,fn(unit)=>fallback),fn(unit)=>fallback);
}
fn profile(s:Source,id:String)->List<Value> {
    let empty:List<Value>=[];
    return foldl(s.profiles,empty,fn(a)=>fn(old)=>if a.id==id {a.values} else {old});
}
fn compatible(a:List<Value>,b:List<Value>)->Bool {
    if length(a)!=length(b) {return false;}
    return foldl(a,true,fn(v)=>fn(ok)=>ok && find(b,v.name).fold(fn(q)=>(q.rgb==None)==(v.rgb==None),fn(unit)=>false));
}
fn bounds(name:String)->r.Point {
    if name=="sunAltitude" {return r.point(-1.5707963267948966f64,1.5707963267948966f64,1f64);}
    if name=="sunSize" {return r.point(0.001f64,0.3f64,1f64);}
    if name=="sunStrength" {return r.point(0f64,8f64,1f64);}
    if name=="aerialDensity" {return r.point(0f64,64f64,1f64);}
    if name=="aerialStart" {return r.point(0f64,1e6f64,1f64);}
    if name=="cloudShadowSoftness" {return r.point(0f64,1000f64,1f64);}
    return scalarBounds(name);
}
fn scalarBounds(name:String)->r.Point {
    if name=="daylight"||name=="overcast"||name=="aerialContrast"||name=="cloudShadowStrength" {
        return r.point(0f64,1f64,1f64);
    }
    return r.point(-1e6f64,1e6f64,choose(name=="sunAzimuth",1f64,0f64));
}
fn valid(v:Value)->Bool {
    let a=bounds(v.name);
    if v.rgb!=None {return a.z==0f64;}
    if v.name=="zenith"||v.name=="horizon"||v.name=="ground"||v.name=="overcastColor"||v.name=="sunColor" {return false;}
    return k.bounded(v.number,a.x,a.y);
}
fn values(v:List<Value>)->Bool {
    return foldl(v,true,fn(a)=>fn(ok)=>ok&&valid(a)&&length(v.filter(fn(q)=>q.name==a.name))==1);
}
fn blank()->Key {return Key{at:0f64,profile:"",ease:"smooth"};}
fn clip(s:Source,id:String)->Sequence {
    let empty=Sequence{id:"",duration:0f64,loop:false,keys:[]};
    return foldl(s.sequences,empty,fn(q)=>fn(old)=>if q.id==id {q} else {old});
}
fn validKeys(s:Source,c:Sequence)->Bool {
    if !k.bounded(c.duration,0f64,1e9f64)||c.duration<=0f64||length(c.keys)==0||length(c.keys)>2048 {return false;}
    let first=c.keys.at_or(0,blank());
    let start=profile(s,first.profile);
    var last:f64= -1f64;
    var ok:Bool=first.at==0f64;
    for a in c.keys {
        let exists=length(s.profiles.filter(fn(q)=>q.id==a.profile))==1;
        let ease=a.ease=="linear"||a.ease=="smooth"||a.ease=="hold";
        ok=ok&&a.at>last&&a.at<c.duration&&ease&&exists&&compatible(start,profile(s,a.profile));
        last=a.at;
    }
    return ok;
}

record Stop {at:f64,ease:String,value:Value,}
record Course {initial:Value,owner:String,speed:f64,offset:f64,duration:f64,loop:Bool,keys:List<Stop>,}
record Fade {index:u32,at:f64,duration:f64,ease:String,from:Value,to:Value,}
record Channel {course:Course,fades:List<Fade>,}
record Program {source:Source,pins:List<Pin>,channels:List<Channel>,}
fn fixed(v:Value,id:String)->Course {
    return Course{initial:v,owner:id,speed:0f64,offset:0f64,duration:0f64,loop:false,keys:[]};
}
fn course(s:Source,a:Track,c:Sequence,v:Value)->Course {
    let keys=c.keys.map(fn(q)=>Stop{at:q.at,ease:q.ease,
        value:find(profile(s,q.profile),v.name).fold(fn(z)=>z,fn(unit)=>v)});
    let first=keys.at_or(0,Stop{at:0f64,ease:"linear",value:v});
    let end=Stop{..first,at:c.duration};
    return Course{initial:v,owner:a.id,speed:a.speed,offset:a.offset,duration:c.duration,loop:c.loop,
        keys:if c.loop {keys.concat([end])} else {keys}};
}
fn blend(a:Value,b:Value,ease:String,t:f64)->Value {
    if t<=0f64 {return a;}
    if t>=1f64 {return b;}
    if ease=="hold" {return a;}
    let w=choose(ease=="smooth",k.ease(t),t);
    if a.rgb!=None {
        let x=a.rgb.fold(fn(v)=>v,fn(unit)=>r.zero());
        let y=b.rgb.fold(fn(v)=>v,fn(unit)=>r.zero());
        return Value{..a,rgb:Some(sky.blend(x,y,w))};
    }
    if a.name=="sunAzimuth" {return number(a.name,k.skyAngle(a.number,b.number,w));}
    return number(a.name,k.mix(a.number,b.number,w));
}
// First index strictly after t. Exact keys win even after a hold.
record Bounds {lo:u32,hi:u32,}
fn upper(size:u32,t:f64,read:fn(u32)->f64)->u32 {
    let q=repeat_until(32,Bounds{lo:0,hi:size},fn(a)=>a.lo>=a.hi,fn(i)=>fn(a)=>bisect(a,t,read));
    return q.lo;
}
fn bisect(a:Bounds,t:f64,read:fn(u32)->f64)->Bounds {
    let mid=wrapping_shr(a.lo+a.hi,1);
    if read(mid)<=t {return Bounds{..a,lo:mid+1};}
    return Bounds{..a,hi:mid};
}
fn authored(c:Course,seconds:f64)->Value {
    if length(c.keys)==0 {return c.initial;}
    let t=k.sequenceTime(k.clockTime(seconds,c.speed,c.offset),c.duration,c.loop);
    let base=Stop{at:0f64,ease:"linear",value:c.initial};
    let hi=upper(length(c.keys),t,fn(i)=>c.keys.at_or(i,base).at);
    if hi==0 {return c.initial;}
    let a=c.keys.at_or(hi-1,base);
    if hi==length(c.keys) {return a.value;}
    let b=c.keys.at_or(hi,base);
    return blend(a.value,b.value,a.ease,k.progress(t,a.at,b.at));
}
fn resolve(f:Fade,t:f64)->Value {
    if t>=f.at+f.duration {return f.to;}
    return blend(f.from,f.to,f.ease,(t-f.at)/f.duration);
}
fn idle(v:Value)->Fade {return Fade{index:0,at:0f64,duration:1f64,ease:"linear",from:v,to:v};}
record Change {event:Event,target:List<Value>,index:u32,}
fn indexChannel(c:Course,events:List<Change>)->Channel {
    var previous:Fade=idle(c.initial);
    var seen:Bool=false;
    var fades:Buffer<Fade>=Buffer.empty();
    for q in events {
        let target=find(q.target,c.initial.name);
        if target!=None {
            let e=q.event;
            let from=if seen {resolve(previous,e.at)} else {authored(c,e.at)};
            previous=Fade{index:q.index,at:e.at,duration:e.duration,ease:e.ease,from:from,
                to:target.fold(fn(v)=>v,fn(unit)=>from)};
            fades=fades.push(previous);
            seen=true;
        }
    }
    return Channel{course:c,fades:fades.freeze()};
}
fn compatibleTarget(courses:List<Course>,v:Value)->Bool {
    return length(courses.filter(fn(q)=>q.initial.name==v.name && (q.initial.rgb==None)==(v.rgb==None)))==1;
}
fn schedule(s:Source,pins:List<Pin>,courses:List<Course>)->Result<Program,String> {
    if length(s.events)>2048 {return Err("Too many sky transitions");}
    let order=k.hitOrder(s.events.map(fn(e)=>e.at));
    let empty=Event{at:0f64,duration:0f64,ease:"",profile:""};
    var changes:Buffer<Change>=Buffer.empty();
    var ok:Bool=true;
    var index:u32=0;
    for i in order {
        let e=s.events.at_or(i,empty);
        let target=profile(s,e.profile);
        ok=ok&&k.bounded(e.at,-1e9f64,1e9f64)&&k.bounded(e.duration,0f64,1e9f64)&&e.at+e.duration>e.at &&
            (e.ease=="linear"||e.ease=="smooth")&&length(target)>0 &&
            foldl(target,true,fn(v)=>fn(validType)=>validType&&compatibleTarget(courses,v));
        changes=changes.push(Change{event:e,target:target,index:index});
        index=index+1;
    }
    if !ok {return Err("Invalid sky transition or unbound channel");}
    let ordered=changes.freeze();
    return Ok(Program{source:s,pins:pins,channels:courses.map(fn(c)=>indexChannel(c,ordered))});
}
fn matchesTypes(courses:List<Course>,start:List<Value>)->Bool {
    var ok:Bool=true;
    for q in courses {
        let v=find(start,q.initial.name);
        if v!=None {ok=ok&&v.fold(fn(a)=>(a.rgb==None)==(q.initial.rgb==None),fn(unit)=>false);}
    }
    return ok;
}
fn tracks(s:Source,pins:List<Pin>)->Result<Program,String> {
    var courses:List<Course>=s.defaults.map(fn(v)=>fixed(v,""));
    var ok:Bool=true;
    for a in s.tracks {
        let c=clip(s,a.sequence);
        let start=profile(s,c.keys.at_or(0,blank()).profile);
        let forced=pins.filter(fn(q)=>q.track==a.id);
        let id=forced.at_or(0,Pin{track:"",profile:""}).profile;
        let pinned=profile(s,id);
        if length(forced)>0 {
            ok=ok&&length(s.profiles.filter(fn(q)=>q.id==id))==1&&compatible(start,pinned);
        }
        if !matchesTypes(courses,start) {ok=false;}
        let selected=if length(forced)==0 {start.map(fn(v)=>course(s,a,c,v))} else {pinned.map(fn(v)=>fixed(v,a.id))};
        courses=courses.filter(fn(q)=>find(start,q.initial.name)==None).concat(selected);
    }
    if !ok {return Err("Incompatible sky profiles");}
    return schedule(s,pins,courses);
}
pub fn compile(s:Source,pins:List<Pin>)->Result<Program,String> {
    if length(s.tracks)>128||!values(s.defaults) {return Err("Invalid sky defaults or track count");}
    var ok:Bool=true;
    for p in s.profiles {ok=ok&&values(p.values)&&length(s.profiles.filter(fn(a)=>a.id==p.id))==1;}
    for c in s.sequences {ok=ok&&validKeys(s,c)&&length(s.sequences.filter(fn(a)=>a.id==c.id))==1;}
    for t in s.tracks {
        ok=ok&&label.present(t.id)&&length(s.tracks.filter(fn(a)=>a.id==t.id))==1&&length(clip(s,t.sequence).keys)>0&&
            k.bounded(t.offset,-1e9f64,1e9f64)&&k.bounded(t.speed,-1e6f64,1e6f64);
    }
    for p in pins {
        ok=ok&&length(pins.filter(fn(q)=>q.track==p.track))==1&&length(s.tracks.filter(fn(q)=>q.id==p.track))==1;
    }
    if !ok {return Err("Invalid sky profile, sequence, track or pin");}
    return tracks(s,pins);
}
pub fn withTransitions(p:Program,events:List<Event>)->Result<Program,String> {
    return schedule(Source{..p.source,events:events},p.pins,p.channels.map(fn(c)=>c.course));
}
pub fn interrupt(p:Program,e:Event)->Result<Program,String> {
    return withTransitions(p,p.source.events.concat([e]));
}
record Reading {value:Value,track:String,fade:Option<Fade>,}
fn readChannel(c:Channel,t:f64)->Reading {
    let base=idle(c.course.initial);
    let i=upper(length(c.fades),t,fn(j)=>c.fades.at_or(j,base).at);
    if i==0 {return Reading{value:authored(c.course,t),track:c.course.owner,fade:None};}
    let f=c.fades.at_or(i-1,base);
    return Reading{value:resolve(f,t),track:c.course.owner,fade:Some(f)};
}
pub fn inspect(p:Program,seconds:f64)->List<Reading> {
    return p.channels.map(fn(q)=>readChannel(q,seconds));
}
pub fn sample(p:Program,seconds:f64)->List<Value> {
    return inspect(p,seconds).map(fn(q)=>q.value);
}
pub fn resolved(v:List<Value>)->sky.Profile {
    let a=sky.defaults();
    return sky.Profile{zenith:tint(v,"zenith",a.zenith),horizon:tint(v,"horizon",a.horizon),ground:tint(v,"ground",a.ground),
        sunColor:tint(v,"sunColor",a.sunColor),overcastColor:tint(v,"overcastColor",a.overcastColor),
        sunAzimuth:scalar(v,"sunAzimuth",a.sunAzimuth),sunAltitude:scalar(v,"sunAltitude",a.sunAltitude),
        sunSize:scalar(v,"sunSize",a.sunSize),sunStrength:scalar(v,"sunStrength",a.sunStrength),
        overcast:scalar(v,"overcast",a.overcast)};
}
pub fn frame(p:Program,seconds:f64,backdrop:sky.Backdrop)->sky.Sky {
    return sky.frame(resolved(sample(p,seconds)),backdrop);
}

pub fn named(p:Program,id:String)->Result<List<Value>,String> {
    if length(p.source.profiles.filter(fn(q)=>q.id==id))==0 {return Err("Unknown sky profile");}
    return Ok(profile(p.source,id));
}

// Resolve bindings once, independently of playback time. Each style refers
// to the corresponding unfiltered angular splat in the authored backdrop.
record Style {id:String,gain:Option<String>,tint:Option<String>,}
record Scene {program:Program,backdrop:sky.Backdrop,styles:List<Style>,ramp:Option<String>,field:Option<String>,}
fn gainValid(p:Program,key:String)->Bool {
    let numeric=length(p.channels.filter(fn(c)=>c.course.initial.name==key&&c.course.initial.rgb==None))==1;
    return numeric&&scalar(p.source.defaults,key,0f64)>=0f64&&
        foldl(p.source.profiles,true,fn(a)=>fn(ok)=>ok&&scalar(a.values,key,0f64)>=0f64);
}
fn gainOK(p:Program,key:Option<String>)->Bool {
    return key.fold(fn(name)=>gainValid(p,name),fn(unit)=>true);
}
fn tintOK(p:Program,key:String)->Bool {
    return length(p.channels.filter(fn(c)=>c.course.initial.name==key&&c.course.initial.rgb!=None))==1;
}
pub fn bind(p:Program,b:sky.Backdrop,styles:List<Style>,ramp:Option<String>,field:Option<String>)->Result<Scene,String> {
    if length(styles)!=length(b.splats)||length(styles)>4096||!gainOK(p,ramp)||!gainOK(p,field) {
        return Err("Invalid sky layer count or palette gain");
    }
    var ok:Bool=true;
    var seen:Map<u64,Bool>=Map.empty();
    for a in styles {
        let code=label.id_hash(a.id);
        if seen.get_or(code,false) {ok=ok&&length(styles.filter(fn(q)=>q.id==a.id))==1;}
        ok=ok&&label.present(a.id)&&gainOK(p,a.gain)&&a.tint.fold(fn(key)=>tintOK(p,key),fn(unit)=>true);
        seen=seen.set(code,true);
    }
    if !ok {return Err("Invalid sky splat ID or channel");}
    return Ok(Scene{program:p,backdrop:b,styles:styles,ramp:ramp,field:field});
}
fn gain(v:List<Value>,key:Option<String>,base:f64)->f64 {
    return key.fold(fn(name)=>scalar(v,name,0f64),fn(unit)=>base);
}
fn style(v:List<Value>,layer:sky.Splat,a:Style)->sky.Splat {
    let white=r.point(1f64,1f64,1f64);
    let q=a.tint.fold(fn(name)=>tint(v,name,white),fn(unit)=>white);
    let c=layer.tint;
    return sky.Splat{..layer,tint:r.point(c.x*q.x,c.y*q.y,c.z*q.z),opacity:r.sat(layer.opacity*gain(v,a.gain,1f64))};
}
pub fn boundFrame(scene:Scene,seconds:f64)->sky.Sky {
    let v=sample(scene.program,seconds);
    let b=scene.backdrop;
    let empty=Style{id:"",gain:None,tint:None};
    var rows:Buffer<sky.Splat>=Buffer.empty();
    var i:u32=0;
    for layer in b.splats {
        rows=rows.push(style(v,layer,scene.styles.at_or(i,empty)));
        i=i+1;
    }
    let ramp=sky.Palette{..b.ramp,gain:gain(v,scene.ramp,b.ramp.gain)};
    let field=sky.Palette{..b.field,gain:gain(v,scene.field,b.field.gain)};
    return sky.frame(resolved(v),sky.Backdrop{..b,splats:rows.freeze(),ramp:ramp,field:field});
}
