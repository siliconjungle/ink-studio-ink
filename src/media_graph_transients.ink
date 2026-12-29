module Studio.MediaGraphTransients;
import "std:json" as j;
import "media_graph_audio.ink" as audio;
import "media_graph_records.ink" as v;
import "media_graph_cues.ink" as cues;
import "media_graph_sample.ink" as sample;
import "portauthor_document.ink" as d;
import "portmedia_core.ink" as kernel;
import "media_graph_fft.ink" as fft;
import "js_math.ink" as m;
import "js_number.ink" as num;

record Detection {value:j.Json,events:List<j.Json>,report:j.Json,}
record Point {sample:f64,strength:f64,channel:u32,}
fn selection(source:audio.Audio,raw:j.Json)->Result<List<u32>,String> {
    let number=d.number(raw);
    if raw==j.text("all") {return Ok(kernel.indices(source.channels));}
    if raw==j.text("mix") {return Ok([source.channels]);}
    if v.integer(number,0f64,f64_from_u32(source.channels)-1f64) {return Ok([v.natural(number)]);}
    return Err("Choose all channels, a mix, or a zero-based channel index");
}
fn setup(s:audio.Audio,o:j.Json,name:String)->Result<kernel.Detection,String> {
    let size=v.read(o,"size",kernel.transient_size(f64_from_u32(s.sampleRate)));
    let n=v.natural(size);
    let hop=v.read(o,"hop",size/4f64);
    let gap=v.read(o,"minGap",0.075f64);
    let minimum=v.read(o,"minStrength",0.035f64);
    let sensitivity=v.read(o,"sensitivity",2.5f64);
    if !v.integer(size,16f64,8192f64) || word_and(n,n-1)!=0 || !v.integer(hop,1f64,size/2f64) ||
        !v.range(gap,0f64,10f64) || !v.range(minimum,0.000001f64,100f64) ||
        !v.range(sensitivity,0f64,20f64) || !v.clean(name,120) {return Err("Invalid transient detection settings");}
    let take=selection(s,v.field(o,"channel",j.text("all")))?;
    let frames=audio.frames(s);
    let count=if frames==0 {0f64} else {ceil(f64_from_u32(frames)/hop)+1f64};
    if count>600000f64 || count*f64_from_u32(length(take))*size*m.log2(size)>1.8e9f64 {
        return Err("Transient scan exceeds its transform budget");
    }
    return Ok(kernel.Detection{size:n,hop:v.natural(hop),count:v.natural(count),take:take,
        minGap:gap,minStrength:minimum,sensitivity:sensitivity});
}
fn refine(pcm:kernel.Recording,scan:kernel.Detection,levels:kernel.Rise,i:u32)->Point {
    let center=f64_from_u32(i*scan.hop);
    let half=f64_from_u32(scan.size)/2f64;
    let first=m.max(0f64,center-2f64*f64_from_u32(scan.hop));
    let end=m.min(pcm.frames,center+half+1f64);
    let step=v.natural(m.max(1f64,num.round(pcm.rate*0.0015f64)));
    let fallback=m.max(0f64,m.min(pcm.frames-1f64,center));
    let channel=levels.channel.at_or(i,0);
    let selected=if channel==pcm.channels {audio.mix()} else {audio.channel(channel)};
    let source=audio.Audio{samples:pcm.samples,sampleRate:v.natural(pcm.rate),channels:pcm.channels};
    // Include the prior sample for the accent filter, plus half a window
    // of pre-roll for the energy baseline, in a single interleaved slice.
    let data=audio.select(source,first-half-1f64,v.natural(end-first+half+1f64),selected);
    let index=kernel.onset(data,v.natural(half),v.natural(end-first),step,fallback,center+half>pcm.frames,first);
    return Point{sample:index,strength:levels.strength.at_or(i,0f64),channel:channel};
}
fn silence()->Point {return Point{sample:-1f64,strength:0f64,channel:0};}
// Refine first, then group in source-sample order. A stronger candidate
// replaces its predecessor, moving the origin of the next gap check.
fn suppress(hits:List<Point>,gap:f64)->List<Point> {
    let order=hits.map_indexed(fn(i)=>fn(x)=>wrapping_shl(word_widen_u32_to_u64(v.natural(x.sample)),32) |
        word_widen_u32_to_u64(i)).sort();
    var out:Buffer<Point>=Buffer.empty();
    var prior:Point=silence();
    for key in order {
        let x=hits.at_or(word_narrow_u64_to_u32(key),silence());
        if prior.sample<0f64 {prior=x;} else {
            let action=kernel.select_hit(x.sample-prior.sample,gap,prior.strength,x.strength);
            if action==1 {out=out.push(prior);}
            if action!=0 {prior=x;}
        }
    }
    if prior.sample>=0f64 {out=out.push(prior);}
    return out.freeze();
}
fn channelFlux(pcm:kernel.Recording,scan:kernel.Detection,plan:kernel.Plan,channel:u32,prior:kernel.Rise)->kernel.Rise {
    let source=audio.Audio{samples:pcm.samples,sampleRate:v.natural(pcm.rate),channels:pcm.channels};
    let selection=if channel==pcm.channels {audio.mix()} else {audio.channel(channel)};
    var levels:List<f64>=[];
    var strength:Buffer<f64>=Buffer.empty();
    var channels:Buffer<u32>=Buffer.empty();
    for i in kernel.indices(scan.count) {
        let first=f64_from_u32(i*scan.hop)-f64_from_u32(scan.size)/2f64;
        let data=audio.select(source,first,scan.size,selection);
        // Every bin of a silent window is zero. There is no positive
        // difference, and the next attack must start at a zero baseline.
        let silent=foldl(data,true,fn(x)=>fn(zero)=>zero && x==0f64);
        let frame=if silent {kernel.Flux{levels:[],strength:0f64}} else {kernel.flux(fft.spectrum(data,plan,true),levels)};
        levels=frame.levels;
        let before=prior.strength.at_or(i,0f64);
        strength=strength.push(m.max(frame.strength,before));
        channels=channels.push(if frame.strength>before {channel} else {prior.channel.at_or(i,channel)});
    }
    return kernel.Rise{strength:strength.freeze(),channel:channels.freeze()};
}
fn points(pcm:kernel.Recording,scan:kernel.Detection)->List<Point> {
    if scan.count==0 {return [];}
    let plan=kernel.plan(scan.size,"hann");
    var flux:kernel.Rise=kernel.Rise{strength:[],channel:[]};
    for channel in scan.take {flux=channelFlux(pcm,scan,plan,channel,flux);}
    let history=v.natural(m.max(4f64,num.round(0.24f64*pcm.rate/f64_from_u32(scan.hop))));
    let levels=flux;
    let candidates=kernel.attacks(levels.strength,history,scan.minStrength,scan.sensitivity);
    let refined=candidates.map(fn(i)=>refine(pcm,scan,levels,i)).filter(fn(x)=>x.sample>=0f64);
    return suppress(refined,m.max(1f64,ceil(scan.minGap*pcm.rate)));
}
fn event(x:Point,hz:u32,channels:u32,name:String)->j.Json {
    let channel=if x.channel==channels {j.text("mix")} else {v.number(f64_from_u32(x.channel))};
    let origin=j.object([v.num("sample",x.sample),v.whole("sampleRate",hz),v.num("strength",x.strength),d.member("channel",channel)]);
    let at=j.object([v.num("numerator",x.sample),v.whole("denominator",hz)]);
    return j.object([v.str("id",string_concat("hit-",v.token(x.sample))),v.str("name",name),d.member("timecode",at),d.member("detected",origin)]);
}
pub fn detectTransients(input:audio.Audio,settings:j.Json)->Result<Detection,String> {
    let s=audio.audio(input)?;
    let name=v.string(v.field(settings,"name",j.text("Hit")));
    let scan=setup(s,settings,name)?;
    let pcm=kernel.Recording{samples:s.samples,channels:s.channels,frames:f64_from_u32(audio.frames(s)),rate:f64_from_u32(s.sampleRate)};
    let hits=points(pcm,scan);
    let track=cues.makeMusicalEvents(hits.map(fn(x)=>event(x,s.sampleRate,s.channels,name)))?;
    let events=v.rows(track,"events");
    let report=j.object([v.whole("sampleRate",s.sampleRate),v.whole("size",scan.size),v.whole("hop",scan.hop),
        v.whole("frames",scan.count),v.whole("count",length(events))]);
    return Ok(Detection{value:track,events:events,report:report});
}
pub fn detect(source:audio.Audio,options:j.Json)->Result<Detection,String> {return detectTransients(source,options);}
fn marker(row:j.Json)->j.Json {
    let point=d.get(row,"detected");
    return j.object([v.str("id",v.key(row)),d.member("at",d.get(point,"sample")),v.str("kind","attack"),
        d.member("strength",d.get(point,"strength"))]);
}
fn proposals(s:audio.Audio,o:j.Json)->Result<j.Json,String> {
    if !d.has(o,"detect") {return Ok(j.array([]));}
    let result=detectTransients(s,d.get(o,"detect"))?;
    return Ok(j.array(result.events.map(fn(x)=>marker(x))));
}
pub fn create(input:audio.Audio,options:j.Json)->Result<j.Json,String> {
    let fields=d.get(options,"source");
    if !v.only(options,["source","detect"]) || (fields!=j.null() && !v.only(fields,["id","asset"])) ||
        (d.has(options,"detect") && !d.object(d.get(options,"detect"))) {return Err("Invalid sample slice options");}
    let sound=audio.audio(input)?;
    let info=d.overlay(j.object([v.str("id","recording"),v.whole("sampleRate",sound.sampleRate),
        v.whole("channels",sound.channels),v.whole("frames",audio.frames(sound))]),d.fields(fields));
    let s=sample.sourceInfo(info)?;
    let markers=proposals(sound,options)?;
    return sample.original(s,markers);
}
pub fn proposeSampleSlices(source:audio.Audio,options:j.Json)->Result<sample.Output,String> {
    let settings=d.overlay(j.object([d.member("detect",j.object([]))]),d.fields(options));
    let value=create(source,settings)?;
    return Ok(sample.Output{value:value});
}
