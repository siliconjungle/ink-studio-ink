module Studio.MediaGraphCatalog;
import "std:json" as j;
import "media_graph_records.ink" as v;
import "media_graph_audio.ink" as audio;
import "media_graph_provenance.ink" as provenance;
import "media_graph_recipe.ink" as recipe;
import "portauthor_document.ink" as d;
import "animation_events.ink" as text;
import "js_math.ink" as m;

record Capture {value:audio.Audio,entry:j.Json,}
pub fn kinds()->List<String> {return ["file","mic","world","instrument","stem","bus","graph"];}
fn attributes()->List<String> {return ["id","label","material","articulation","pitch","tags","license"];}
fn sourceKeys()->List<String> {return ["kind","name","reference","firstSample","endSample","sampleRate","gain","recipe"];}

// Match the pitch spelling accepted by the catalog. String notes have an
// octave and an integer result. Numeric metadata also permits fractions.
fn octave(s:String,start:u32)->f64 {
    let negative=text.byte(s,start)==45;
    let first=start+choose(negative,1,0);
    let n=string_byte_len(s);
    if n<=first || n>first+2 || !v.digit(text.byte(s,first)) {return m.nan();}
    let a=f64_from_u32(text.byte(s,first)-48);
    let sign=choose(negative,-1f64,1f64);
    if first+1==n {return sign*a;}
    let b=text.byte(s,first+1);
    return if v.digit(b) {sign*(10f64*a+f64_from_u32(b-48))} else {m.nan()};
}
fn note(s:String)->f64 {
    let code=text.byte(s,0);
    let upper=if code>=97 && code<=103 {code-32} else {code};
    if upper<65 || upper>71 {return m.nan();}
    let semitone=[9f64,11f64,0f64,2f64,4f64,5f64,7f64].at_or(upper-65,0f64);
    let wide=string_slice(s,1,4).fold(fn(x)=>x,fn(e)=>"");
    let sharp=text.byte(s,1)==35 || wide=="♯";
    let flat=text.byte(s,1)==98 || wide=="♭";
    let start:u32=if wide=="♯" || wide=="♭" {4} else {choose(sharp || flat,2,1)};
    return (octave(s,start)+1f64)*12f64+semitone+choose(sharp,1f64,choose(flat,-1f64,0f64));
}
pub fn pitchOf(value:j.Json)->Result<f64,String> {
    if v.isString(value) {
        let n=note(v.string(value));
        if !v.integer(n,0f64,127f64) {return Err("Expected a pitch name with an octave in the MIDI range");}
        return Ok(n);
    }
    let n=d.number(value);
    if !v.range(n,0f64,127f64) {return Err("Sample pitch needs a MIDI note name or number");}
    return Ok(n);
}
fn validEntry(raw:j.Json)->Bool {
    let channels=v.value(raw,"channels");
    let rate=v.value(raw,"sampleRate");
    let frames=v.value(raw,"frames");
    return v.only(raw,attributes().concat(["sampleRate","channels","frames","duration","source","asset","print"])) &&
        v.id(v.key(raw)) && v.label(d.text(raw,"label"),512) && v.optionalText(raw,"material",512) &&
        v.optionalText(raw,"articulation",512) && v.integer(rate,1f64,768000f64) &&
        v.integer(channels,1f64,64f64) && v.integer(frames,1f64,32000000f64/channels) &&
        v.value(raw,"duration")==frames/rate && (!d.has(raw,"asset") || v.hash(d.text(raw,"asset")));
}
fn validTags(tags:j.Json,license:j.Json)->Bool {
    let rows=v.items(tags);
    return v.isArray(tags) && length(rows)<=32 && foldl(rows,true,fn(x)=>fn(ok)=>ok && v.label(v.string(x),512)) &&
        v.only(license,["id","credit","url"]) && v.label(v.key(license),512) && v.optionalText(license,"credit",512) &&
        v.optionalText(license,"url",512);
}
fn validSource(s:j.Json,rate:f64,frames:f64)->Bool {
    let first=v.value(s,"firstSample");
    let gain=v.read(s,"gain",1f64);
    return v.only(s,sourceKeys()) && v.inSet(d.text(s,"kind"),kinds()) && v.label(d.text(s,"name"),512) &&
        v.optionalText(s,"reference",512) && v.value(s,"sampleRate")==rate &&
        v.integer(first,0f64,9007199254740991f64-frames) && v.value(s,"endSample")==first+frames && gain>0f64 && gain<=1f64;
}
fn deduplicate(tags:j.Json)->j.Json {
    var out:List<j.Json>=[];
    for row in v.items(tags) {
        if !foldl(out,false,fn(x)=>fn(found)=>found || x==row) {out=out.concat([row]);}
    }
    return j.array(out);
}
fn pitch(raw:j.Json)->Result<List<j.Member>,String> {
    if !d.has(raw,"pitch") {return Ok([]);}
    let n=pitchOf(d.get(raw,"pitch"))?;
    return Ok([v.num("pitch",n)]);
}
fn trace(raw:j.Json)->Result<List<j.Member>,String> {
    if !d.has(raw,"print") {return Ok([]);}
    let info=provenance.metadata(d.get(raw,"print"),raw)?;
    return Ok([d.member("print",info)]);
}
fn withRecipe(source:j.Json)->Result<j.Json,String> {
    if !d.has(source,"recipe") {return Ok(source);}
    let normalized=recipe.normalize(d.get(source,"recipe"))?;
    return Ok(d.overlay(source,[d.member("recipe",normalized)]));
}
pub fn entry(raw:j.Json)->Result<j.Json,String> {
    if !validEntry(raw) {return Err("Invalid audio sample catalog entry");}
    let tags=v.field(raw,"tags",j.array([]));
    let license=v.field(raw,"license",j.object([v.str("id","unknown")]));
    if !validTags(tags,license) {return Err("Invalid audio sample tags or license");}
    let source=d.get(raw,"source");
    if !validSource(source,v.value(raw,"sampleRate"),v.value(raw,"frames")) {
        return Err("A sample needs a named source and a matching absolute sample range");
    }
    let noteFields=pitch(raw)?;
    let printFields=trace(raw)?;
    let origin=withRecipe(source)?;
    let fields=[d.member("tags",deduplicate(tags)),d.member("license",license),d.member("source",origin)];
    return Ok(d.overlay(v.omit(raw,["pitch","print"]),noteFields.concat(printFields).concat(fields)));
}
pub fn describe(input:audio.Audio,metadata:j.Json,source:j.Json)->Result<j.Json,String> {
    let sound=audio.audio(input)?;
    if !v.only(metadata,attributes()) {return Err("Invalid audio sample metadata");}
    let frames=audio.frames(sound);
    return entry(d.overlay(metadata,[v.whole("sampleRate",sound.sampleRate),v.whole("channels",sound.channels),
        v.whole("frames",frames),v.num("duration",f64_from_u32(frames)/f64_from_u32(sound.sampleRate)),d.member("source",source)]));
}
fn located(s:j.Json,rate:f64,n:f64,first:f64,end:f64)->Result<j.Json,String> {
    let base=if d.get(s,"firstSample")==j.null() {0f64} else {v.value(s,"firstSample")};
    if !v.integer(base,0f64,9007199254740991f64-n) || v.read(s,"endSample",base+n)!=base+n ||
        v.read(s,"sampleRate",rate)!=rate {return Err("Capture source does not match the input audio");}
    return Ok(d.overlay(s,[v.num("sampleRate",rate),v.num("firstSample",base+first),v.num("endSample",base+end)]));
}
pub fn capture(input:audio.Audio,options:j.Json)->Result<Capture,String> {
    if !v.only(options,["sample","source","firstSample","endSample"]) {
        return Err("Sample capture needs metadata, a source and an optional frame range");
    }
    let sound=audio.audio(input)?;
    let frames=f64_from_u32(audio.frames(sound));
    let first=v.read(options,"firstSample",0f64);
    let end=v.read(options,"endSample",frames);
    let source=d.get(options,"source");
    if !v.integer(first,0f64,frames-1f64) || !v.integer(end,first+1f64,frames) || !v.only(source,sourceKeys()) {
        return Err("Capture range is outside the audio or has an invalid source");
    }
    let origin=located(source,f64_from_u32(sound.sampleRate),frames,first,end)?;
    let pcm=sound.samples.drop(v.natural(first)*sound.channels).take(v.natural(end-first)*sound.channels);
    let value=audio.Audio{..sound,samples:pcm};
    let metadata=describe(value,d.get(options,"sample"),origin)?;
    return Ok(Capture{value:value,entry:metadata});
}
pub fn captureSample(source:audio.Audio,settings:j.Json)->Result<Capture,String> {return capture(source,settings);}
