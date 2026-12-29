module Studio.MediaGraphLayers;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portmedia_core.ink" as kernel;
import "portmedia_spectral.ink" as dsp;
import "portmedia_formula.ink" as formula;
import "media_graph_assets.ink" as assets;
import "media_graph_audio.ink" as audio;
import "media_graph_records.ink" as v;
import "media_graph_transients.ink" as transients;
import "js_number.ink" as num;

record Split {harmonic:audio.Audio,percussive:audio.Audio,report:j.Json,}
record Session {value:j.Json,assets:List<assets.Asset>,report:j.Json,}
fn odd(n:f64)->Bool {return v.integer(n,3f64,63f64) && word_and(v.natural(n),1)==1;}
fn config(s:audio.Audio,raw:j.Json)->Result<dsp.Separation,String> {
    let rate=f64_from_u32(s.sampleRate);
    if !v.only(raw,["size","hop","timeMedian","frequencyMedian","sharpness","balance"]) ||
        !v.integer(rate,8000f64,96000f64) || s.channels>2 || length(s.samples)==0 {
        return Err("Harmonic/percussive separation needs nonempty mono or stereo PCM at 8–96 kHz");
    }
    let size=v.read(raw,"size",dsp.default_size(rate));
    let n=v.natural(size);
    let hop=v.read(raw,"hop",size/4f64);
    let timeMedian=v.read(raw,"timeMedian",dsp.median_size(rate,hop));
    let frequencyMedian=v.read(raw,"frequencyMedian",13f64);
    let sharpness=v.read(raw,"sharpness",2f64);
    let balance=v.read(raw,"balance",1f64);
    if !v.integer(size,128f64,8192f64) || word_and(n,n-1)!=0 || !v.integer(hop,size/8f64,size/2f64) ||
        !odd(timeMedian) || !odd(frequencyMedian) || !v.range(sharpness,0.5f64,4f64) || !v.range(balance,0.25f64,4f64) {
        return Err("Invalid harmonic/percussive FFT, median windows or mask settings");
    }
    let o=dsp.Separation{size:n,hop:v.natural(hop),timeMedian:v.natural(timeMedian),frequencyMedian:v.natural(frequencyMedian),
        sharpness:sharpness,balance:balance};
    if !dsp.separation_budget(f64_from_u32(audio.frames(s)),f64_from_u32(s.channels),o) {
        return Err("Harmonic/percussive separation exceeds its spectral budget. Shorten the recording or lower FFT overlap and median sizes");
    }
    return Ok(o);
}
fn report(s:audio.Audio,o:dsp.Separation,layers:dsp.Split)->j.Json {
    return j.object([v.whole("sampleRate",s.sampleRate),v.whole("channels",s.channels),v.whole("frames",audio.frames(s)),
        v.whole("size",o.size),v.whole("hop",o.hop),v.whole("timeMedian",o.timeMedian),v.whole("frequencyMedian",o.frequencyMedian),
        v.num("sharpness",o.sharpness),v.num("balance",o.balance),v.num("layerGain",layers.layerGain),
        v.num("harmonicPeak",layers.harmonicPeak),v.num("percussivePeak",layers.percussivePeak)]);
}
pub fn split(source:audio.Audio,settings:j.Json)->Result<Split,String> {
    let s=audio.audio(source)?;
    let o=config(s,settings)?;
    let pcm=kernel.Recording{rate:f64_from_u32(s.sampleRate),frames:f64_from_u32(audio.frames(s)),channels:s.channels,samples:s.samples};
    let layers=dsp.separate(pcm,o);
    return Ok(Split{harmonic:audio.Audio{..s,samples:layers.harmonic},percussive:audio.Audio{..s,samples:layers.percussive},
        report:report(s,o,layers)});
}
fn hits(pcm:audio.Audio,detect:j.Json)->Result<List<kernel.Detected>,String> {
    if detect==j.boolean(false) {return Ok([]);}
    let defaults=j.object([v.num("minGap",0.068f64),v.num("minStrength",0.022f64)]);
    let result=transients.detectTransients(pcm,d.overlay(defaults,d.fields(detect)))?;
    if length(result.events)>510 {return Err("Too many detected hits for one session. Increase the gap or turn detection off");}
    return Ok(result.events.map(fn(row)=>d.get(row,"detected")).map(fn(x)=>kernel.Detected{
        sample:v.value(x,"sample"),strength:v.value(x,"strength")}));
}
fn take(name:String,from:f64,to:f64,pin:f64)->j.Json {
    let sync=j.object([v.num("sample",pin)]);
    let main=j.object([v.str("asset",name),d.member("sync",sync),v.num("fromSample",from),v.num("toSample",to)]);
    return j.object([d.member("main",main)]);
}
fn clip(key:String,track:String,row:dsp.Clip,gain:f64)->j.Json {
    let source=take(track,row.fromSample,row.toSample,row.sample);
    let fields=[v.str("id",key),v.str("track",track),d.member("spot",j.object([v.num("samples",row.sample)])),
        v.str("take","main"),d.member("takes",source)];
    let level=if gain!=1f64 {fields.concat([v.num("gain",gain)])} else {fields};
    if row.fadeIn==0f64 && row.fadeOut==0f64 {return j.object(level);}
    let fades=j.object([v.num("inSamples",row.fadeIn),v.num("outSamples",row.fadeOut),v.str("curve","linear")]);
    return j.object(level.concat([d.member("fades",fades)]));
}
fn key(sample:f64)->String {return string_concat("hit-",v.token(sample));}
fn frame(name:String,hz:u32,shots:f64,clips:List<j.Json>)->j.Json {
    let shot=j.object([v.str("id","recording"),v.num("frames",shots)]);
    let picture=j.object([v.whole("fps",30),v.entries("shots",[shot])]);
    return j.object([v.str("format","ink-studio/audio-editorial"),v.whole("version",1),v.str("id",name),v.whole("sampleRate",hz),
        d.member("picture",picture),d.member("map",j.object([v.whole("tempo",120)])),v.entries("clips",clips)]);
}
fn compose(name:String,source:Split,found:List<kernel.Detected>,tail:f64)->Session {
    let hz=source.harmonic.sampleRate;
    let rate=f64_from_u32(hz);
    let frames=f64_from_u32(audio.frames(source.harmonic));
    let handles=formula.handles(rate,formula.Shape_handles_0{layerGain:v.value(source.report,"layerGain")});
    let raw=found.map_indexed(fn(i)=>fn(hit)=>dsp.cut(found,i,hit,handles.lead));
    let cuts=if length(raw)==0 || raw.at_or(0,dsp.empty_cut()).boundary!=0f64 {[dsp.empty_cut()].concat(raw)} else {raw};
    let sections=cuts.map_indexed(fn(i)=>fn(cut)=>dsp.clip(cuts,i,cut,frames,handles.overlap));
    let harmonic=dsp.Clip{sample:0f64,fromSample:0f64,toSample:frames,fadeIn:0f64,fadeOut:0f64,strength:-1f64};
    let first=clip("harmonic","harmonic",harmonic,handles.restoreGain);
    let clips=sections.map(fn(row)=>clip(if row.strength<0f64 {"percussion-lead"} else {key(row.sample)},"percussive",row,handles.restoreGain));
    let shots=ceil((frames+num.round(tail*rate))*30f64/rate);
    let document=frame(name,hz,shots,[first].concat(clips));
    let peaks=found.map(fn(hit)=>j.object([v.str("id",key(hit.sample)),v.num("sample",hit.sample),v.num("strength",hit.strength)]));
    let info=d.overlay(source.report,[v.entries("hits",peaks),v.num("restoreGain",handles.restoreGain)]);
    let inputs=[assets.Asset{name:"harmonic",source:source.harmonic},assets.Asset{name:"percussive",source:source.percussive}];
    return Session{value:document,assets:inputs,report:info};
}
pub fn session(input:audio.Audio,options:j.Json)->Result<Session,String> {
    let detect=v.field(options,"detect",j.object([]));
    if !v.only(options,["id","separation","detect","tail"]) ||
        (detect!=j.boolean(false) && !v.only(detect,["size","hop","minGap","minStrength","sensitivity","channel"])) {
        return Err("Invalid separated session settings");
    }
    let name=v.string(v.field(options,"id",j.text("separated-audio")));
    let tail=v.read(options,"tail",0f64);
    if !v.id(name) || !v.range(tail,0f64,8f64) {return Err("Invalid separated session ID or tail");}
    let layers=split(input,v.field(options,"separation",j.object([])))?;
    let found=hits(layers.percussive,detect)?;
    return Ok(compose(name,layers,found,tail));
}
pub fn separateHarmonicPercussive(source:audio.Audio,options:j.Json)->Result<Split,String> {return split(source,options);}
pub fn separateEditorial(source:audio.Audio,options:j.Json)->Result<Session,String> {return session(source,options);}
