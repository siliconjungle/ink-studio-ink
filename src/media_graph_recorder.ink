module Studio.MediaGraphRecorder;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portmedia_core.ink" as core;
import "animation_timecode.ink" as tc;
import "animation_events.ink" as text;
import "media_graph_assets.ink" as bank;
import "media_graph_audio.ink" as audio;
import "media_graph_records.ink" as v;
import "media_graph_time.ink" as time;
import "media_graph_takes.ink" as takes;

// Broadcast Wave metadata travels alongside the immutable audio port,
// keyed by the corresponding asset name. A recording may override its
// file's timeReference without changing another channel's alignment.
record Bank {values:List<bank.Asset>,bwf:j.Json,}
record Recording {
    id:String,asset:String,kind:String,scene:String,take:String,channels:List<u32>,
    anchors:j.Json,reference:j.Json,source:audio.Audio,frames:f64,direct:Bool,
}
record Catalog {assets:Bank,rate:f64,rows:List<Recording>,}
record Sync {pin:f64,alignment:String,}
pub fn token(s:String)->Bool {
    let n=string_byte_len(s);
    if n==0 || n>192 || v.units(s)>64 || !text.visible(s,0) {return false;}
    var i:u32=n-1;
    while i>0 && text.byte(s,i)>=128 && text.byte(s,i)<192 limit 3 {i=i-1;}
    return text.visible(s,i);
}
// Time references can be unsigned 64-bit decimal strings with leading
// zeroes. Subtract the recorder epoch before converting the local pin.
pub fn clockSample(x:j.Json)->Bool {
    if v.integer(d.number(x),0f64,9007199254740991f64) {return true;}
    let s=v.string(x);
    let n=string_byte_len(s);
    if n==0 || n>20 || !repeat_until(n,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>v.digit(text.byte(s,i))) {return false;}
    return tc.less(time.integer(s).digits,time.integer("18446744073709551616").digits);
}
fn exact(x:j.Json)->tc.Integer {
    return if v.isString(x) {time.integer(v.string(x))} else {time.number(d.number(x)).n};
}
pub fn sync(recording:Recording,link:j.Json,rate:f64)->Sync {
    let name=d.text(link,"anchor");
    if d.has(recording.anchors,name) {return Sync{pin:v.value(recording.anchors,name),alignment:"marked"};}
    if d.has(link,"recorderSample") && clockSample(recording.reference) {
        let stamp=tc.Ratio{n:exact(d.get(link,"recorderSample")),d:tc.positive([1])};
        let scale=tc.div(time.number(f64_from_u32(recording.source.sampleRate)),time.number(rate));
        let index=tc.coordinate(stamp,scale,false);
        let local=time.scalar(tc.combine(index,tc.negate(exact(recording.reference))));
        if local>=0f64 && local<recording.frames {return Sync{pin:local,alignment:"broadcast-wave"};}
    }
    return Sync{pin:-1f64,alignment:""};
}
fn valid(row:j.Json)->Bool {
    let anchors=v.coalesce(row,"anchors",j.object([]));
    return v.only(row,["id","asset","scene","take","kind","channels","timeReference","anchors"]) && v.id(v.key(row)) &&
        v.id(d.text(row,"asset")) && token(d.text(row,"scene")) && token(d.text(row,"take")) &&
        v.inSet(d.text(row,"kind"),["boom","lav","adr"]) && (!d.has(row,"timeReference") || clockSample(d.get(row,"timeReference"))) &&
        takes.table(anchors,128) && foldl(d.fields(anchors),true,fn(p)=>fn(ok)=>ok && v.integer(d.number(p.value),0f64,32e6f64));
}
fn channels(row:j.Json,n:u32)->Result<List<u32>,String> {
    let defaults=if n==1 {[j.number("0")]} else {[j.number("0"),j.number("1")]};
    let values=v.items(v.coalesce(row,"channels",j.array(defaults)));
    let lanes=values.map(fn(x)=>v.natural(d.number(x)));
    if length(lanes)<1 || length(lanes)>2 || (length(lanes)==2 && lanes.at_or(0,0)==lanes.at_or(1,0)) ||
        (n>2 && !d.has(row,"channels")) || !foldl(values,true,fn(x)=>fn(ok)=>ok && v.integer(d.number(x),0f64,f64_from_u32(n)-1f64)) {
        return Err("Choose the channel or stereo pair on a polyphonic recorder file");
    }
    return Ok(lanes);
}
fn read(row:j.Json,sources:Bank,prior:List<String>)->Result<Recording,String> {
    let asset=d.text(row,"asset");
    let found:Result<audio.Audio,String>=bank.find(sources.values,asset).fold(fn(s)=>Ok(s),fn(u)=>Err("Invalid or duplicate field-recorder source"));
    let pcm=found?;
    let source=(if !v.inSet(asset,prior) {audio.audio(pcm)} else {Ok(pcm)})?;
    let lanes=channels(row,source.channels)?;
    let anchors=v.coalesce(row,"anchors",j.object([]));
    let frames=f64_from_u32(audio.frames(source));
    if !foldl(d.fields(anchors),true,fn(p)=>fn(ok)=>ok && d.number(p.value)<frames) {return Err("Recorder anchor lies outside its source");}
    let file=d.get(sources.bwf,asset);
    let reference=v.field(row,"timeReference",d.get(file,"timeReference"));
    let direct=length(lanes)==source.channels && lanes==core.indices(source.channels);
    return Ok(Recording{id:v.key(row),asset:asset,kind:d.text(row,"kind"),scene:d.text(row,"scene"),take:d.text(row,"take"),
        channels:lanes,anchors:anchors,reference:reference,source:source,frames:frames,direct:direct});
}
pub fn catalog(settings:j.Json,assets:Bank,rate:f64)->Result<Catalog,String> {
    let rows=v.rows(settings,"recordings");
    if !v.only(settings,["recordings","links"]) || !v.isArray(d.get(settings,"recordings")) || length(rows)>256 ||
        !v.isArray(d.get(settings,"links")) || length(v.rows(settings,"links"))>128 {
        return Err("Relink needs a field-recorder catalog and a clip link list");
    }
    if !v.distinct(rows.map(fn(x)=>v.key(x))) || !foldl(rows,true,fn(r)=>fn(ok)=>ok && valid(r)) {
        return Err("Invalid or duplicate field-recorder source");
    }
    var recordings:Buffer<Recording>=Buffer.empty();
    var loaded:List<String>=[];
    var error:String="";
    for row in rows {
        if error=="" {
            let item=read(row,assets,loaded);
            error=item.fold(fn(x)=>"",fn(e)=>e);
            for r in item.fold(fn(x)=>[x],fn(e)=>[]) {
                recordings=recordings.push(r);
                if !v.inSet(r.asset,loaded) {loaded=loaded.concat([r.asset]);}
            }
        }
    }
    if error!="" {return Err(error);}
    return Ok(Catalog{assets:assets,rate:rate,rows:recordings.freeze()});
}
fn extract(samples:List<f64>,channels:u32,lanes:List<u32>)->List<f64> {
    let first=lanes.at_or(0,0);
    let second=lanes.at_or(1,channels);
    var slot:u32=0;
    var a:f64=0f64;
    var b:f64=0f64;
    var out:Buffer<f64>=Buffer.empty();
    for sample in samples {
        if slot==first {a=sample;}
        if slot==second {b=sample;}
        slot=slot+1;
        if slot==channels {
            out=out.push(a);
            if second<channels {out=out.push(b);}
            slot=0;
        }
    }
    return out.freeze();
}
pub fn pick(take:Recording)->audio.Audio {
    let s=take.source;
    return audio.Audio{sampleRate:s.sampleRate,channels:length(take.channels),samples:extract(s.samples,s.channels,take.channels)};
}
