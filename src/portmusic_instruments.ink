module StudioMusicInstruments;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "portmusic_native.ink" as r;
import "portmusic_synth.ink" as synth;
import "portmusic_polyphony.ink" as poly;

pub fn hash(units:List<u32>)->u32 {return poly.salt(units);}
pub fn plain(standard:Bool,bare:Bool)->Bool {return standard || bare;}
pub fn fields(keys:List<String>,allowed:List<String>)->Bool {
    var ok:Bool=true;
    for k in keys {
        let present=foldl(allowed,false,fn(name)=>fn(found)=>found || name==k);
        ok=ok && present;
    }
    return ok;
}
fn letter(c:u32)->Bool {return (c>=65 && c<=90) || (c>=97 && c<=122);}
pub fn id(units:List<u32>,name:String)->Bool {
    let size=length(units);
    if size==0 || size>48 || !letter(units.at_or(0,0)) {return false;}
    var ok:Bool=name!="constructor" && name!="prototype" && name!="__proto__";
    for c in units {ok=ok && (letter(c) || (c>=48 && c<=57) || c==95 || c==45);}
    return ok;
}
record Parameter {value:f64,fallback:f64,missing:Bool,lo:f64,hi:f64,}
record Options {values:List<f64>,bad:u32,}
pub fn options(params:List<Parameter>)->Options {
    var bad:u32=0;
    var i:u32=0;
    var values:Buffer<f64>=Buffer.empty();
    for p in params {
        let x=if p.missing {p.fallback} else {p.value};
        i=i+1;
        if bad==0 && !(is_finite(x) && x>=p.lo && x<=p.hi) {bad=i;}
        values=values.push(x);
    }
    return Options{values:values.freeze(),bad:bad};
}

// Arbitrary patch data stays with the caller. The metadata queries operate
// on stable handles, retaining duplicates and the caller's object identity.
record ZoneInfo {handle:u32,art:u32,assets:List<u32>,}
record Patch {kind:String,hat:Bool,zones:List<ZoneInfo>,nodes:List<List<ZoneInfo>>,names:List<u32>,}
fn sample_zones(p:Patch)->List<ZoneInfo> {
    if p.kind=="sample" {return p.zones;}
    var out:Buffer<ZoneInfo>=Buffer.empty();
    if p.kind=="graph" {for group in p.nodes {for z in group {out=out.push(z);}}}
    return out.freeze();
}
fn names(p:Patch,open:u32)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    if p.kind=="zoned" {for z in p.zones {if z.art!=0 {out=out.push(z.art);}}}
    for name in p.names {out=out.push(name);}
    for z in sample_zones(p) {if z.art!=0 {out=out.push(z.art);}}
    if p.kind=="drum" && p.hat {out=out.push(open);}
    return out.freeze();
}
record Metadata {zones:List<u32>,assets:List<u32>,articulations:List<u32>,}
pub fn metadata(root:Patch,children:List<Patch>,open:u32)->Metadata {
    var articulations:Buffer<u32>=Buffer.empty();
    var selected:Buffer<ZoneInfo>=Buffer.empty();
    if root.kind=="zoned" {
        for child in children {
            if child.kind!="zoned" {
                for a in names(child,open) {articulations=articulations.push(a);}
                for z in sample_zones(child) {selected=selected.push(z);}
            }
        }
    } else {for z in sample_zones(root) {selected=selected.push(z);}}
    for a in names(root,open) {articulations=articulations.push(a);}
    let zones=selected.freeze();
    var assets:Buffer<u32>=Buffer.empty();
    if root.kind=="zoned" {for z in zones {if z.art!=0 {articulations=articulations.push(z.art);}}}
    for z in zones {for asset in z.assets {assets=assets.push(asset);}}
    return Metadata{zones:zones.map(fn(z)=>z.handle),assets:assets.freeze(),articulations:articulations.freeze()};
}

record Zone {low:f64,high:f64,soft:f64,loud:f64,art:String,}
pub fn select(zones:List<Zone>,midi:f64,velocity:f64,art:String)->u32 {
    var first:u32=0;
    var specific:u32=0;
    var i:u32=0;
    for z in zones {
        i=i+1;
        if midi>=z.low && midi<=z.high && velocity>=z.soft && velocity<=z.loud {
            if first==0 && z.art=="" {first=i;}
            if specific==0 && art!="" && z.art==art {specific=i;}
        }
    }
    return if specific!=0 {specific} else {first};
}
pub fn alternate(count:f64,roundRobin:f64)->f64 {return n.remainder(roundRobin,count);}
pub fn db(gain:f64)->f64 {return m.pow(10f64,gain/20f64);}
record Sample {frames:f64,ratio:f64,offset:f64,span:f64,gain:f64,start:f64,end:f64,fade:f64,rate:f64,looped:Bool,oneShot:Bool,}
pub fn prepare(length:f64,channels:f64,rate:f64,root:f64,tune:f64,bend:f64,frequency:f64,skip:f64,
    gain:f64,level:f64,velocity:f64,start:f64,end:f64,fade:f64,looped:Bool,oneShot:Bool)->Sample {
    let frames=length/channels;
    let base=440f64*m.pow(2f64,(root-69f64)/12f64);
    let ratio=m.pow(2f64,(tune+bend)/1200f64)*(if root<0f64 {1f64} else {frequency/base});
    let offset=skip*rate;
    return Sample{frames:frames,ratio:ratio,offset:offset,span:m.max(0f64,(frames-offset)/(ratio*rate)),
        gain:gain*level*m.pow(velocity,0.72f64),start:start*rate,end:end*rate,fade:fade*rate,rate:rate,looped:looped,oneShot:oneShot};
}
pub fn duration_start(span:f64)->synth.Bounds {return synth.duration_start(span);}
pub fn duration_step(state:synth.Bounds,travel:f64,span:f64)->synth.Bounds {return synth.duration_step(state,travel,span);}
pub fn duration(sample:Sample,span:f64,gate:f64,release:f64)->f64 {
    if sample.oneShot {return span;}
    return if sample.looped {gate+release} else {m.min(span,gate+release)};
}
record Point {at:f64,next:f64,blend:f64,inside:Bool,}
fn point(pos:f64,frames:f64,channels:f64,ch:f64)->Point {
    let at=floor(pos);
    return Point{at:at*channels+ch,next:(at+1f64)*channels+ch,blend:pos-at,inside:!(at>=frames)};
}
record Read {main:Point,other:Point,mix:f64,cross:Bool,}
pub fn read(s:Sample,t:f64,channels:f64,ch:f64)->Read {
    let raw=s.offset+t*s.ratio*s.rate;
    let pos=if s.looped && raw>=s.end {
        if s.fade!=0f64 {s.start+s.fade+n.remainder(raw-s.end,s.end-s.start-s.fade)}
        else {s.start+n.remainder(raw-s.start,s.end-s.start)}
    } else {raw};
    let channel=if channels==1f64 {0f64} else {ch};
    let cross=s.fade!=0f64 && pos>=s.end-s.fade;
    let progress=pos-s.end+s.fade;
    return Read{main:point(pos,s.frames,channels,channel),other:point(s.start+progress,s.frames,channels,channel),
        mix:if cross {progress/s.fade} else {0f64},cross:cross};
}
fn interpolate(p:Point,x:f64,y:f64)->f64 {return if p.inside {x+(y-x)*p.blend} else {0f64};}
fn clamp(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
record Envelope {attack:f64,decay:f64,sustain:f64,release:f64,}
pub fn signal(cursor:Read,x:f64,y:f64,a:f64,b:f64,s:Sample,env:Envelope,t:f64,gate:f64,duration:f64)->f64 {
    let main=interpolate(cursor.main,x,y);
    let value=if cursor.cross {main*(1f64-cursor.mix)+interpolate(cursor.other,a,b)*cursor.mix} else {main};
    let shape=if s.oneShot {clamp(t*1100f64)*clamp((duration-t)*250f64)}
        else {synth.level(env.attack,env.decay,env.sustain,env.release,t,gate)};
    return value*s.gain*shape;
}

record Note {frequency:f64,fromHz:f64,bend:f64,glide:f64,vibrato:f64,velocity:f64,bright:f64,pitchMax:f64,salt:u32,}
fn phase(note:Note,time:f64,travel:f64)->f64 {
    return synth.phase(note.frequency,note.fromHz,note.bend,note.glide,note.vibrato,time,travel);
}
fn level(e:Envelope,t:f64,gate:f64)->f64 {return synth.level(e.attack,e.decay,e.sustain,e.release,t,gate);}
pub fn sustain(gate:f64,release:f64)->f64 {return gate+release;}
pub fn synth_prepare(p:r.Shape_synth_prepare_0,note:Note,rate:f64)->r.Shape_synth_signal_1 {
    let a=r.synth_prepare(p,note.bright,note.frequency,note.velocity,note.pitchMax,rate);
    return r.Shape_synth_signal_1{accent:a.accent,upper:a.upper,index:a.index,gain:a.gain,spread:a.spread};
}
pub fn synth_tick(p:r.Shape_synth_signal_0,kind:String,rate:f64,note:Note,v:r.Shape_synth_signal_1,
    env:Envelope,t:f64,frame:u32,travel:f64,gate:f64)->f64 {
    return r.synth_signal(p,kind,rate,phase(note,t,travel),t,level(env,t,gate),
        poly.noise(frame,note.salt),poly.noise(frame-1,note.salt),poly.noise(frame+1,note.salt),v);
}
record Tines {second:f64,third:f64,strike:f64,}
fn partial(upper:f64,ratio:f64,gain:f64,rate:f64)->f64 {return gain*clamp((0.5f64-upper*ratio/rate)*12f64);}
pub fn keys_prepare(p:r.Shape_keys_0,note:Note,rate:f64)->Tines {
    let bright=(0.35f64+0.65f64*note.bright)*(0.35f64+0.65f64*note.velocity);
    let upper=note.frequency*note.pitchMax;
    return Tines{second:partial(upper,1.999f64,0.20f64*p.tine,rate),third:partial(upper,3.998f64,0.38f64*p.bite*bright,rate),
        strike:partial(upper,6.84f64,0.26f64*p.bite*bright,rate)};
}
pub fn keys_tick(p:r.Shape_keys_0,note:Note,v:Tines,env:Envelope,t:f64,frame:u32,travel:f64,gate:f64)->f64 {
    return r.keys(p,phase(note,t,travel),t,poly.noise(frame,note.salt),poly.noise(frame-1,note.salt),
        note.velocity,v.second,v.third,v.strike,level(env,t,gate));
}
pub fn decay(kind:String,open:Bool,d:f64)->f64 {return if kind=="hat" && open {d*2.5f64} else {d};}
pub fn drum_tick(kind:String,p:r.Shape_drum_0,note:Note,t:f64,frame:u32,travel:f64,duration:f64)->f64 {
    return r.drum(kind,p,t,travel,poly.noise(frame,note.salt),poly.noise(frame-1,note.salt),duration,note.velocity,note.bright);
}
pub fn overlap(a:Zone,b:Zone)->Bool {
    return a.art==b.art && a.low<=b.high && b.low<=a.high && a.loud>b.soft && b.loud>a.soft;
}
pub fn scale(x:f64,gain:f64)->f64 {return x*gain;}
pub fn authored(gate:f64,held:f64,time:f64,start:f64)->f64 {return m.max(gate,held+(time-start));}
record Effect {signal:f64,memory:f64,}
pub fn express(x:f64,prev:f64,hz:f64,t:f64,filter:Bool,coef:f64,rough:Bool,amount:f64,fadeIn:f64,gain:f64)->Effect {
    let filtered=if filter {prev+(x-prev)*coef} else {x};
    let rate=m.min(70f64,m.max(28f64,hz*0.24f64));
    let depth=0.64f64*amount;
    let center=1f64-depth*0.5f64;
    let swing=depth*0.5f64;
    let ratio=if rough {(center+swing*m.sin((rate*t+0.25f64)*6.283185307179586f64))/sqrt(center*center+swing*swing*0.5f64)} else {1f64};
    let fade=if n.truthy(fadeIn) {m.sin(clamp(t/fadeIn)*3.141592653589793f64/2f64)} else {1f64};
    return Effect{signal:filtered*ratio*fade*gain,memory:filtered};
}
pub fn release_allowed(start:f64,gate:f64,choke:f64)->Bool {return !(choke<=start+gate+1e-8f64);}
pub fn velocity(v:f64,gain:f64)->f64 {return clamp(v*gain);}
record Release {frame:f64,duration:f64,}
pub fn release(gate:f64,rate:f64,body:f64,tail:f64)->Release {
    return Release{frame:n.negate(floor(n.negate(gate*rate-1e-7f64))),duration:m.max(body,gate+tail)};
}
record Mix {body:Bool,tail:Bool,at:f64,index:f64,}
pub fn play(t:f64,frame:f64,gate:f64,body:f64,tail:f64,first:f64)->Mix {
    return Mix{body:t<body,tail:t>=gate && t-gate<tail,at:t-gate,index:frame-first};
}
pub fn combine(a:f64,b:f64)->f64 {return a+b;}
