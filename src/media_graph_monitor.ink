module Studio.MediaGraphMonitor;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portmedia_core.ink" as core;
import "media_graph_records.ink" as v;
import "media_graph_meter.ink" as meter;
import "media_graph_assets.ink" as assets;
import "media_graph_audio.ink" as audio;
import "js_math.ink" as m;

record Mode {name:String,lowHz:f64,highHz:f64,}
record Output {value:audio.Audio,report:j.Json,}
fn mode(settings:j.Json,rate:f64)->Result<Mode,String> {
    if !v.only(settings,["mode","lowHz","highHz"]) {return Err("Invalid mixer monitor settings");}
    let name=v.string(v.field(settings,"mode",j.text("stereo")));
    let low=v.read(settings,"lowHz",260f64);
    let high=v.read(settings,"highHz",m.min(4600f64,rate*0.45f64));
    let valid=if name=="small-speaker" {
        v.range(low,80f64,1200f64) && v.range(high,m.max(1500f64,low*2f64),rate*0.48f64)
    } else {(name=="stereo" || name=="mono") && !d.has(settings,"lowHz") && !d.has(settings,"highHz")};
    if !valid {return Err("Invalid monitoring mode or speaker bandwidth");}
    return Ok(Mode{name:name,lowHz:low,highHz:high});
}
fn mono(samples:List<f64>,channels:u32)->List<f64> {
    if channels==1 {return samples;}
    var out:Buffer<f64>=Buffer.empty();
    var first:Bool=true;
    var left:f64=0f64;
    for x in samples {
        if first {left=x;} else {out=out.push((left+x)*0.5f64);}
        first= !first;
    }
    return out.freeze();
}
fn audition(source:audio.Audio,settings:Mode)->audio.Audio {
    if settings.name=="stereo" {return source;}
    let data=mono(source.samples,source.channels);
    let initial=core.Delay{a:0f64,b:0f64};
    let heard=if settings.name=="small-speaker" {
        core.speaker(data,f64_from_u32(source.sampleRate),settings.lowHz,settings.highHz,initial,initial).data
    } else {data};
    return audio.Audio{..source,channels:1,samples:heard};
}
fn focusReport(input:audio.Audio,source:audio.Audio,settings:Mode,trim:f64,rms:f64,output:f64)->Result<j.Json,String> {
    let stem=meter.pcm(input)?;
    if stem.sampleRate!=source.sampleRate || audio.frames(stem)!=audio.frames(source) {
        return Err("Focus audio must match mix duration and sample rate");
    }
    let heard=audition(stem,settings);
    let original=meter.levels(stem.samples,stem.channels).rms;
    let monitor=meter.levels(heard.samples,heard.channels).rms;
    // The absolute level includes the mix trim. In the relative comparison
    // the common gain cancels, even if the stem itself would have clipped.
    return Ok(j.object([d.member("originalRmsDbFS",meter.level(original)),
        d.member("monitorRmsDbFS",meter.level(monitor*trim)),d.member("changeDb",meter.relative(monitor*trim,original)),
        d.member("originalRelativeDb",meter.relative(original,rms)),d.member("monitorRelativeDb",meter.relative(monitor,output))]));
}
pub fn preview(input:audio.Audio,settings:j.Json,focus:Option<audio.Audio>)->Result<Output,String> {
    let source=meter.pcm(input)?;
    let config=mode(settings,f64_from_u32(source.sampleRate))?;
    let heard=audition(source,config);
    let stats=meter.levels(heard.samples,heard.channels);
    let trim=1f64/m.max(1f64,stats.peak);
    let value=if trim<1f64 {audio.Audio{..heard,samples:core.adjust(heard.samples,trim,false)}} else {heard};
    let before=meter.measure(source,0,audio.frames(source));
    let after:Result<j.Json,String>=if config.name=="stereo" {Ok(before)} else {meter.meter(value,j.object([]))};
    let monitor=after?;
    let bandwidth=if config.name=="small-speaker" {[d.member("bandwidth",
        j.object([v.num("lowHz",config.lowHz),v.num("highHz",config.highHz)]))]} else {[]};
    let extra:Result<List<j.Member>,String>=focus.fold(fn(s)=>focusReport(s,source,config,trim,meter.levels(source.samples,source.channels).rms,stats.rms)
        .fold(fn(r)=>Ok([d.member("focus",r)]),fn(e)=>Err(e)),fn(u)=>Ok([]));
    let refs=extra?;
    let report=j.object([v.str("mode",config.name),d.member("outputGainDb",meter.level(trim)),
        d.member("source",before),d.member("monitor",monitor)].concat(bandwidth).concat(refs));
    return Ok(Output{value:value,report:report});
}
pub fn monitorMix(source:audio.Audio,options:j.Json,references:List<assets.Asset>)->Result<Output,String> {
    if length(references)>1 || !foldl(references,true,fn(row)=>fn(ok)=>ok && row.name=="focus") {
        return Err("Unknown monitor reference");
    }
    return preview(source,options,assets.find(references,"focus"));
}
