module Studio.MediaGraphRecipe;
import "std:json" as j;
import "media_graph_records.ink" as v;
import "portauthor_document.ink" as d;
import "portmedia_recipe.ink" as recipe;
import "portmedia_patches.ink" as patches;

fn renderSettings(raw:j.Json,family:String)->Result<j.Json,String> {
    if !v.only(raw,["sampleRate","duration","peak","encoding"]) {return Err("Invalid sound recipe render settings");}
    let rate=v.read(raw,"sampleRate",48000f64);
    let duration=v.read(raw,"duration",patches.duration(family));
    let peak=v.read(raw,"peak",0.75f64);
    let encoding=v.string(v.field(raw,"encoding",j.text("pcm24")));
    if !v.integer(rate,8000f64,96000f64) || !v.range(duration,0.04f64,4f64) || !v.range(peak,0.01f64,1f64) ||
        !v.inSet(encoding,["pcm16","pcm24","float32"]) {
        return Err("Sound recipes need a bounded duration, sample rate, peak and WAV encoding");
    }
    return Ok(j.object([v.num("sampleRate",rate),v.num("duration",duration),v.num("peak",peak),v.str("encoding",encoding)]));
}
pub fn shapeKeys()->List<String> {return ["pitchSemitones","sweep","attack","brightness","noise","decay"];}
pub fn shapeDefaults(duration:f64)->j.Json {
    return j.object([v.whole("pitchSemitones",0),v.whole("sweep",1),v.whole("attack",1),v.whole("brightness",1),
        v.whole("noise",1),v.whole("decay",1),v.num("attackReferenceDuration",duration)]);
}
fn shapeOptions(raw:j.Json,duration:f64)->Result<j.Json,String> {
    let names=shapeKeys();
    if !v.only(raw,names.concat(["attackReferenceDuration"])) {return Err("Unknown sound recipe shape control");}
    let out=d.overlay(shapeDefaults(duration),d.fields(raw));
    if !v.range(v.value(out,"attackReferenceDuration"),0.04f64,4f64) {return Err("Invalid attack reference duration");}
    let limits=patches.limits(duration);
    var issue:String="";
    var i:u32=0;
    for name in names {
        let bounds=limits.at_or(i,patches.Limit{lo:0f64,hi:0f64,spread:0f64});
        if issue=="" && !v.range(v.value(out,name),bounds.lo,bounds.hi) {issue=name;}
        i=i+1;
    }
    if issue!="" {return Err(string_concat("Invalid sound recipe shape control ",issue));}
    return Ok(out);
}
fn increasing(values:List<f64>)->Bool {
    var previous:f64= -1f64;
    var ok:Bool=true;
    for point in values {
        ok=ok && point<1f64 && (if previous<0f64 {point==0f64} else {point>previous});
        previous=point;
    }
    return ok;
}
fn steps(raw:j.Json)->Result<j.Json,String> {
    let rows=v.items(raw);
    if length(rows)<1 || length(rows)>32 {return Err("Use one to 32 pitch steps");}
    if !increasing(rows.map(fn(x)=>v.value(x,"at"))) || !foldl(rows,true,fn(x)=>fn(ok)=>ok &&
        v.only(x,["at","semitones"]) && v.range(v.value(x,"semitones"),-24f64,24f64)) {
        return Err("Pitch steps need increasing positions starting at zero and offsets of up to 24 semitones");
    }
    return Ok(j.array(rows.map(fn(x)=>j.object([d.member("at",d.get(x,"at")),d.member("semitones",d.get(x,"semitones"))]))));
}
fn sweep(raw:j.Json)->Result<j.Json,String> {
    if !v.only(raw,["fromSemitones","toSemitones","curve"]) {return Err("Invalid one-shot pitch sweep");}
    let a=v.read(raw,"fromSemitones",0f64);
    let b=v.read(raw,"toSemitones",0f64);
    let k=v.read(raw,"curve",1f64);
    if !v.range(a,-24f64,24f64) || !v.range(b,-24f64,24f64) || !v.range(k,0.25f64,4f64) {
        return Err("Pitch sweep requires offsets of up to 24 semitones and a curve from 0.25 to 4");
    }
    return Ok(j.object([v.num("fromSemitones",a),v.num("toSemitones",b),v.num("curve",k)]));
}
fn retrigger(raw:j.Json)->Result<j.Json,String> {
    if !v.only(raw,["positions","gate"]) {return Err("Invalid one-shot retrigger");}
    let points=v.rows(raw,"positions");
    let gate=v.read(raw,"gate",0.8f64);
    if length(points)<2 || length(points)>16 || !v.range(gate,0.1f64,1f64) {
        return Err("Use two to 16 retrigger positions and a gate from 0.1 to 1");
    }
    if !increasing(points.map(fn(x)=>d.number(x))) {return Err("Retrigger positions must increase from zero and stay below one");}
    return Ok(j.object([v.entries("positions",points),v.num("gate",gate)]));
}
fn bed(raw:j.Json)->Result<j.Json,String> {
    if !v.only(raw,["color","level"]) {return Err("Invalid one-shot noise");}
    let color=v.string(v.field(raw,"color",j.text("white")));
    let level=v.read(raw,"level",0.4f64);
    if !v.inSet(color,["white","pink","brown"]) || !v.range(level,0f64,1f64) {return Err("Invalid one-shot noise color or level");}
    return Ok(j.object([v.str("color",color),v.num("level",level)]));
}
fn cutoff(raw:j.Json,rate:f64)->Result<j.Json,String> {
    if !v.only(raw,["type","fromHz","toHz"]) {return Err("Invalid one-shot filter sweep");}
    let name=v.string(v.field(raw,"type",j.text("lowpass")));
    let a=v.value(raw,"fromHz");
    let b=v.value(raw,"toHz");
    if !v.inSet(name,["lowpass","highpass"]) || !v.range(a,20f64,rate*0.49f64) || !v.range(b,20f64,rate*0.49f64) {
        return Err("Filter sweep cutoffs must be between 20 Hz and 49% of the render rate");
    }
    return Ok(j.object([v.str("type",name),v.num("fromHz",a),v.num("toHz",b)]));
}
fn punch(raw:j.Json)->Result<j.Json,String> {
    if !v.only(raw,["amount","decayMs"]) {return Err("Invalid one-shot envelope punch");}
    let amount=v.read(raw,"amount",1f64);
    let decay=v.read(raw,"decayMs",24f64);
    if !v.range(amount,0f64,3f64) || !v.range(decay,1f64,120f64) {return Err("Invalid punch amount or decay time");}
    return Ok(j.object([v.num("amount",amount),v.num("decayMs",decay)]));
}
fn parameter(name:String,raw:j.Json,rate:f64)->Result<j.Json,String> {
    if name=="pitchSweep" {return sweep(raw);}
    if name=="pitchSteps" {return steps(raw);}
    if name=="retrigger" {return retrigger(raw);}
    if name=="noise" {return bed(raw);}
    if name=="filter" {return cutoff(raw,rate);}
    if name=="punch" {return punch(raw);}
    if !v.range(d.number(raw),0.05f64,0.95f64) {return Err("Pulse width must be between 0.05 and 0.95");}
    return Ok(raw);
}
fn accumulate(previous:Result<j.Json,String>,raw:j.Json,name:String,rate:f64)->Result<j.Json,String> {
    let row=previous?;
    if !d.has(raw,name) {return Ok(row);}
    let value=parameter(name,d.get(raw,name),rate)?;
    return Ok(d.overlay(row,[d.member(name,value)]));
}
fn synthOptions(raw:j.Json,rate:f64)->Result<j.Json,String> {
    let names=["pitchSweep","pitchSteps","pulseWidth","retrigger","noise","filter","punch"];
    if !v.only(raw,names) {return Err("Unknown one-shot synth control");}
    let start:Result<j.Json,String>=Ok(j.object([]));
    return foldl(names,start,fn(name)=>fn(previous)=>accumulate(previous,raw,name,rate));
}
pub fn retro(raw:j.Json,rate:f64)->Result<j.Json,String> {
    if !v.only(raw,["type","rateHz","bits","interpolation","wet"]) ||
        v.field(raw,"type",j.text("retro-sampler"))!=j.text("retro-sampler") {return Err("Expected a retro-sampler insert");}
    let hz=v.read(raw,"rateHz",rate);
    let bits=v.read(raw,"bits",0f64);
    let mode=v.string(v.field(raw,"interpolation",j.text("hold")));
    let wet=v.read(raw,"wet",1f64);
    if !v.range(hz,100f64,rate) || !(bits==0f64 || v.integer(bits,2f64,24f64)) ||
        !v.inSet(mode,["hold","linear","cubic"]) || !v.range(wet,0f64,1f64) {
        return Err("Invalid retro capture rate, bit depth, interpolation or wet level");
    }
    return Ok(j.object([v.str("type","retro-sampler"),v.num("rateHz",hz),v.num("bits",bits),v.str("interpolation",mode),v.num("wet",wet)]));
}
pub fn timing(family:String,hz:f64,shape:j.Json,synth:j.Json)->recipe.Timing {
    let trigger=d.get(synth,"retrigger");
    let points=if trigger==j.null() {[0f64]} else {v.rows(trigger,"positions").map(fn(x)=>d.number(x))};
    return recipe.Timing{family:family,rate:hz,reference:v.value(shape,"attackReferenceDuration"),
        positions:points,gate:v.read(trigger,"gate",1f64)};
}
pub fn attackError()->String {return "Attack needs to fit inside every layer. Shorten the attack or increase the duration.";}
fn controls(source:j.Json,settings:j.Json,family:String)->Result<List<j.Member>,String> {
    let hz=v.value(settings,"sampleRate");
    let duration=v.value(settings,"duration");
    let shape=shapeOptions(v.field(source,"shape",j.object([])),duration)?;
    let synth=synthOptions(v.field(source,"synth",j.object([])),hz)?;
    let insert=retro(v.field(source,"retro",j.object([])),hz)?;
    let check=d.has(source,"shape") || d.has(synth,"retrigger");
    if check && !recipe.fits(timing(family,hz,shape,synth),duration,v.value(shape,"attack"),false) {return Err(attackError());}
    return Ok([d.member("shape",shape),d.member("synth",synth),d.member("retro",insert)].filter(fn(x)=>d.has(source,x.key)));
}
pub fn normalize(source:j.Json)->Result<j.Json,String> {
    let family=d.text(source,"family");
    let seed=v.value(source,"seed");
    let id=v.string(v.field(source,"id",j.text(family)));
    if !v.only(source,["format","version","id","family","seed","render","shape","synth","retro"]) ||
        d.text(source,"format")!="ink-studio/sound-recipe" || v.value(source,"version")!=1f64 ||
        patches.duration(family)==0f64 || !v.id(id) || !v.integer(seed,-9007199254740991f64,9007199254740991f64) {
        return Err("Expected a version 1 sound recipe with a known family and an integer seed");
    }
    let settings=renderSettings(v.field(source,"render",j.object([])),family)?;
    let extra=controls(source,settings,family)?;
    return Ok(j.object([v.str("format","ink-studio/sound-recipe"),v.whole("version",1),v.str("id",id),
        v.str("family",family),v.num("seed",seed),d.member("render",settings)].concat(extra)));
}
