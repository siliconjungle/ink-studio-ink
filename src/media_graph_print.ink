module Studio.MediaGraphPrint;
import "std:json" as j;
import "media_graph_records.ink" as v;
import "media_graph_audio.ink" as audio;
import "media_graph_catalog.ink" as catalog;
import "media_graph_provenance.ink" as provenance;
import "portauthor_document.ink" as d;
import "animation_events.ink" as text;

// The two ports may have different channel counts. All ranges and markers
// refer to sample frames, including the reported end-exclusive boundary.
record Sources {dry:Option<audio.Audio>,wet:Option<audio.Audio>,}
record Defaults {seed:f64,time:f64,}
record Print {audio:Sources,entries:j.Json,report:j.Json,}
record Tap {name:String,sound:audio.Audio,}
record Window {first:f64,end:f64,hz:u32,}
record Settings {raw:j.Json,taps:List<Tap>,window:Window,markers:List<j.Json>,seed:f64,time:f64,}
pub fn defaults()->Defaults {return Defaults{seed:0f64,time:0f64};}
fn taps(input:Sources)->List<Tap> {
    let dry=input.dry.fold(fn(x)=>[Tap{name:"dry",sound:x}],fn(u)=>[]);
    return dry.concat(input.wet.fold(fn(x)=>[Tap{name:"wet",sound:x}],fn(u)=>[]));
}
fn firstTap(rows:List<Tap>)->audio.Audio {
    return rows.at_or(0,Tap{name:"",sound:audio.Audio{sampleRate:0,channels:0,samples:[]}}).sound;
}
fn validSettings(raw:j.Json)->Bool {
    let sample=d.get(raw,"sample");
    return v.only(raw,["sample","range","markers","seed","time","source","projectHash","traces"]) &&
        v.id(v.key(sample)) && text.nonblank(d.text(sample,"label"));
}
fn references(raw:j.Json,names:List<String>)->Bool {
    let traces=v.field(raw,"traces",j.object([]));
    let source=d.get(raw,"source");
    return v.only(v.field(raw,"range",j.object([])),["firstSample","endSample"]) && v.only(traces,names) &&
        foldl(d.fields(traces),true,fn(pair)=>fn(ok)=>ok && v.only(pair.value,provenance.traceKeys())) &&
        (source==j.null() || v.only(source,["reference"]));
}
fn selectWindow(rows:List<Tap>,range:j.Json)->Result<Window,String> {
    if !foldl(rows,true,fn(row)=>fn(ok)=>ok && audio.audio(row.sound).fold(fn(x)=>true,fn(e)=>false)) {
        return Err("Expected bounded interleaved normalized audio");
    }
    let base=firstTap(rows);
    let frames=f64_from_u32(audio.frames(base));
    let first=v.read(range,"firstSample",0f64);
    let end=v.read(range,"endSample",frames);
    if !foldl(rows,true,fn(t)=>fn(ok)=>ok && t.sound.sampleRate==base.sampleRate &&
        (d.has(range,"endSample") || f64_from_u32(audio.frames(t.sound))==frames)) {
        return Err("Paired prints need the same sample rate and an explicit end when tap lengths differ");
    }
    if !v.integer(first,0f64,frames-1f64) || !foldl(rows,true,fn(t)=>fn(ok)=>ok &&
        v.integer(end,first+1f64,f64_from_u32(audio.frames(t.sound)))) {
        return Err("Audio print range is outside a selected tap");
    }
    let channels=foldl(rows,0f64,fn(t)=>fn(total)=>total+f64_from_u32(t.sound.channels));
    if (end-first)*channels>32000000f64 {return Err("Audio print exceeds its PCM budget");}
    return Ok(Window{first:first,end:end,hz:base.sampleRate});
}
fn localMarkers(raw:j.Json,window:Window)->Result<List<j.Json>,String> {
    let markers=v.field(raw,"markers",j.array([]));
    let rows=v.items(markers);
    if !v.isArray(markers) || length(rows)>4096 {return Err("Invalid audio print markers");}
    if !foldl(rows,true,fn(row)=>fn(ok)=>ok && d.object(row) && v.integer(v.value(row,"at"),window.first,window.end-1f64)) {
        return Err("Audio print marker is outside its source window");
    }
    return Ok(rows.map(fn(row)=>d.overlay(row,[v.num("at",v.value(row,"at")-window.first)])));
}
fn resolve(input:Sources,raw:j.Json,ctx:Defaults)->Result<Settings,String> {
    let rows=taps(input);
    if length(rows)==0 || !validSettings(raw) {return Err("Expected audio print takes and sample metadata");}
    if !references(raw,rows.map(fn(t)=>t.name)) {return Err("Invalid audio print range or graph references");}
    let window=selectWindow(rows,d.get(raw,"range"))?;
    let markers=localMarkers(raw,window)?;
    let seed=v.read(raw,"seed",ctx.seed);
    let at=v.read(raw,"time",ctx.time);
    if !v.integer(seed,-9007199254740991f64,9007199254740991f64) || !is_finite(at) {return Err("Invalid audio print provenance");}
    return Ok(Settings{raw:raw,taps:rows,window:window,markers:markers,seed:seed,time:at});
}
fn address(trace:j.Json,name:String)->j.Json {
    let target=d.get(trace,"target");
    let output=d.get(target,"output");
    let node=d.get(target,"node");
    if output!=j.null() {return output;}
    return if node==j.null() {j.text(name)} else {node};
}
fn sampleFor(s:Settings,name:String)->j.Json {
    let sample=d.get(s.raw,"sample");
    if length(s.taps)==1 {return sample;}
    let id=string_concat(v.key(sample),string_concat("-",name));
    let label=string_concat(d.text(sample,"label"),string_concat(" (",string_concat(name,")")));
    return d.overlay(sample,[v.str("id",id),v.str("label",label)]);
}
fn capture(s:Settings,t:Tap)->Result<catalog.Capture,String> {
    let trace=d.get(d.get(s.raw,"traces"),t.name);
    let source=j.object([v.str("kind","graph"),d.member("name",address(trace,t.name))].concat(d.fields(d.get(s.raw,"source"))));
    let captured=catalog.capture(t.sound,j.object([d.member("sample",sampleFor(s,t.name)),d.member("source",source),
        v.num("firstSample",s.window.first),v.num("endSample",s.window.end)]))?;
    let base=[v.whole("version",1),v.str("take",t.name),v.num("seed",s.seed),v.num("time",s.time)];
    let meta=j.object(base.concat(v.keep(s.raw,["projectHash"])).concat(d.fields(trace)).concat([v.entries("markers",s.markers)]));
    // capture already validated the catalog fields. Attach the checked
    // trace with the same field order as a second catalog normalization.
    let info=provenance.metadata(meta,captured.entry)?;
    let fields=v.keep(captured.entry,["pitch"]).concat([d.member("print",info)]);
    let entry=d.overlay(v.omit(captured.entry,["pitch"]),fields);
    return Ok(catalog.Capture{..captured,entry:entry});
}
fn append(previous:Result<Print,String>,settings:Settings,tap:Tap)->Result<Print,String> {
    let out=previous?;
    let take=capture(settings,tap)?;
    let values=if tap.name=="dry" {Sources{..out.audio,dry:Some(take.value)}} else {Sources{..out.audio,wet:Some(take.value)}};
    return Ok(Print{..out,audio:values,entries:d.overlay(out.entries,[d.member(tap.name,take.entry)])});
}
pub fn prepare(sources:Sources,settings:j.Json,ctx:Defaults)->Result<Print,String> {
    let s=resolve(sources,settings,ctx)?;
    let report=j.object([v.whole("sampleRate",s.window.hz),v.num("firstSample",s.window.first),v.num("endSample",s.window.end),
        v.num("seed",s.seed),v.num("time",s.time),v.entries("takes",s.taps.map(fn(t)=>j.text(t.name)))]);
    let start:Result<Print,String>=Ok(Print{audio:Sources{dry:None,wet:None},entries:j.object([]),report:report});
    return foldl(s.taps,start,fn(t)=>fn(prev)=>append(prev,s,t));
}
pub fn printAudio(sources:Sources,settings:j.Json,seed:f64,time:f64)->Result<Print,String> {
    return prepare(sources,settings,Defaults{seed:seed,time:time});
}
