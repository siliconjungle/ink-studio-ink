module Studio.MediaGraphStems;
import "std:json" as j;
import "animation_timecode.ink" as tc;
import "portauthor_document.ink" as d;
import "portmedia_core.ink" as kernel;
import "media_graph_fft.ink" as axis;
import "js_math.ink" as m;
import "media_graph_assets.ink" as assets;
import "media_graph_audio.ink" as audio;
import "media_graph_clock.ink" as clock;
import "media_graph_input.ink" as input;
import "media_graph_records.ink" as v;
import "media_graph_replay.ink" as replay;
import "media_graph_spectrum.ink" as spectrum;
import "media_graph_time.ink" as time;

record Lane {name:String,follower:kernel.Follower,}
record Timing {start:tc.Ratio,startSeconds:f64,duration:tc.Ratio,endSeconds:f64,count:u32,rate:f64,}
record Prepared {
    name:String,source:audio.Audio,timing:Timing,channels:List<audio.Channel>,peak:Bool,
    lanes:List<Lane>,plan:Option<spectrum.Plan>,work:f64,
}
record Track {name:String,timing:Timing,lanes:List<Lane>,history:List<kernel.Gate>,}
record Analysis {track:Track,pulses:List<j.Json>,}
record Bank {tracks:List<Track>,rate:u32,replay:replay.Replay,recording:j.Json,}
record Sample {value:j.Json,events:List<j.Json>,recording:j.Json,report:j.Json,}

fn tick(n:f64,hz:f64)->tc.Ratio {return tc.div(time.number(n),time.number(hz));}
fn validName(name:String)->Bool {
    return string_byte_len(name)<=32 && clock.id(name) && string_find(name,":",0)==None;
}
fn follower(name:String,raw:j.Json,extra:String)->Result<Lane,String> {
    if !v.only(raw,["attack","release","threshold","resetThreshold",extra]) {
        return Err(string_concat("Invalid stem follower settings for ",name));
    }
    let attack=v.read(raw,"attack",0.01f64);
    let release=v.read(raw,"release",0.12f64);
    let enabled=d.has(raw,"threshold");
    let threshold=v.read(raw,"threshold",0f64);
    let reset=v.read(raw,"resetThreshold",threshold);
    if !v.range(attack,0f64,60f64) || !v.range(release,0f64,60f64) ||
        (enabled && (!v.range(threshold,1e-6f64,2f64) || !v.range(reset,1e-6f64,threshold))) ||
        (!enabled && d.has(raw,"resetThreshold")) {
        return Err(string_concat("Invalid stem follower timing or thresholds for ",name));
    }
    return Ok(Lane{name:name,follower:kernel.Follower{attack:attack,release:release,enabled:enabled,threshold:threshold,reset:reset}});
}
fn lanes(envelope:j.Json,bands:j.Json)->Result<List<Lane>,String> {
    let first=follower("envelope",envelope,"measure")?;
    var out:Buffer<Lane>=Buffer.empty();
    out=out.push(first);
    var error:String="";
    for entry in d.fields(bands) {
        if error=="" {
            let result=follower(entry.key,entry.value,"hz");
            error=result.fold(fn(x)=>"",fn(e)=>e);
            out=out.push(result.fold(fn(x)=>x,fn(e)=>first));
        }
    }
    if error!="" {return Err(error);}
    return Ok(out.freeze());
}
fn channel(raw:j.Json)->audio.Channel {
    if v.integer(d.number(raw),0f64,63f64) {return audio.channel(v.natural(d.number(raw)));}
    let mode=v.string(raw);
    return audio.Channel{mode:if mode=="all" || mode=="mix" {mode} else {"invalid"},index:0};
}
fn band(row:j.Member)->spectrum.Band {
    let pair=v.rows(row.value,"hz");
    return spectrum.Band{name:row.key,low:d.number(pair.at_or(0,j.null())),
        high:if length(pair)==2 {d.number(pair.at_or(1,j.null()))} else {0f64}};
}
fn plan(hz:f64,stepRate:f64,channels:u32,bands:j.Json,fft:j.Json)->Result<Option<spectrum.Plan>,String> {
    if length(d.fields(bands))==0 {return Ok(None);}
    let size:Option<f64>=if d.get(fft,"size")==j.null() {None} else {Some(v.value(fft,"size"))};
    let settings=spectrum.Settings{size:size,window:v.string(v.field(fft,"window",j.text("hann"))),bands:d.fields(bands).map(fn(row)=>band(row))};
    let setup=spectrum.setup(hz,settings,ceil(hz/stepRate),channels)?;
    return Ok(Some(setup));
}
fn fftWork(p:spectrum.Plan,reads:f64,channels:f64)->f64 {
    let n=f64_from_u32(p.transform.n);
    let bins=foldl(p.ranges,0f64,fn(row)=>fn(total)=>total+f64_from_u32(row.hi-row.lo));
    return n*(reads+channels*m.log2(n))+channels*bins;
}
fn span(offset:j.Json,s:audio.Audio,rate:u32)->Result<Timing,String> {
    let start=time.read(offset)?;
    let at=time.seconds(start);
    let frames=f64_from_u32(audio.frames(s));
    let hz=f64_from_u32(s.sampleRate);
    let stepRate=m.min(f64_from_u32(rate),hz);
    let count=v.natural(ceil(frames*stepRate/hz));
    let duration=tick(frames,hz);
    let end=time.seconds(tc.add(start,duration));
    if !v.range(at,-1e9f64,1e9f64) || end>1e9f64 {return Err("Stem exceeds the media time range");}
    return Ok(Timing{start:start,startSeconds:at,duration:duration,endSeconds:end,count:count,rate:stepRate});
}
fn prepare(stem:assets.Asset,raw:j.Json,rate:u32)->Result<Prepared,String> {
    if !v.only(raw,["channel","offset","envelope","bands","fft"]) {return Err("Invalid analysis settings for stem");}
    let source=audio.audio(stem.source)?;
    let timing=span(v.field(raw,"offset",j.number("0")),source,rate)?;
    let bands=v.field(raw,"bands",j.object([]));
    let fft=v.field(raw,"fft",j.object([]));
    if !d.object(bands) || length(d.fields(bands))>24 || !v.only(fft,["size","window"]) ||
        !foldl(d.fields(bands),true,fn(row)=>fn(ok)=>ok && row.key!="envelope" && validName(row.key)) {
        return Err("Invalid stem offset, FFT settings or band names");
    }
    let envelope=v.field(raw,"envelope",j.object([]));
    let followers=lanes(envelope,bands)?;
    let measure=if d.get(envelope,"measure")==j.null() {"rms"} else {d.text(envelope,"measure")};
    if !v.inSet(measure,["peak","rms"]) {return Err("Stem envelope needs rms or peak measurement");}
    let selected=channel(v.field(raw,"channel",j.text("all")));
    let channels=audio.layout(source,selected)?;
    let transform=plan(f64_from_u32(source.sampleRate),timing.rate,length(channels),bands,fft)?;
    let reads=f64_from_u32(if selected.mode=="mix" {source.channels} else {length(channels)});
    let work=transform.fold(fn(p)=>fftWork(p,reads,f64_from_u32(length(channels))),fn(u)=>0f64);
    return Ok(Prepared{name:stem.name,source:source,timing:timing,channels:channels,peak:measure=="peak",lanes:followers,
        plan:transform,work:f64_from_u32(audio.frames(source))*reads+f64_from_u32(timing.count)*work});
}
fn prepareAll(stems:List<assets.Asset>,settings:j.Json,rate:f64)->Result<List<Prepared>,String> {
    let names=stems.map(fn(stem)=>stem.name);
    if length(stems)<1 || length(stems)>16 || !v.distinct(names) || !v.only(settings,names) ||
        !foldl(names,true,fn(name)=>fn(ok)=>ok && validName(name)) || !v.integer(rate,1f64,240f64) {
        return Err("Stem controls need 1 to 16 named stems, valid settings, and a fixed analysis rate");
    }
    var out:Buffer<Prepared>=Buffer.empty();
    var error:String="";
    var work:f64=0f64;
    var count:f64=0f64;
    for stem in stems {
        if error=="" {
            let result=prepare(stem,v.field(settings,stem.name,j.object([])),v.natural(rate));
            error=result.fold(fn(x)=>"",fn(e)=>e);
            for row in result.fold(fn(x)=>[x],fn(e)=>[]) {
                work=work+row.work;
                count=count+f64_from_u32(row.timing.count+1)*f64_from_u32(length(row.lanes));
                out=out.push(row);
            }
        }
    }
    if error!="" {return Err(error);}
    if count>6e6f64 || work>1.6e9f64 {return Err("Stem controls exceed the analysis budget");}
    return Ok(out.freeze());
}

fn envelope(s:Prepared,first:u32,end:u32)->f64 {
    var energy:f64=0f64;
    for selected in s.channels {
        let values=audio.select(s.source,f64_from_u32(first),end-first,selected);
        energy=kernel.stem_energy(values,energy,s.peak);
    }
    return kernel.envelope(energy,f64_from_u32((end-first)*length(s.channels)),s.peak);
}
fn bandLevels(s:Prepared,end:u32,p:spectrum.Plan)->List<f64> {
    let n=p.transform.n;
    let first=f64_from_u32(end)-f64_from_u32(n);
    var peaks:Buffer<f64>=buffer_fill(length(p.ranges),0f64);
    for channel in s.channels {
        let samples=audio.select(s.source,first,n,channel);
        // Trailing windows never read ahead. Mixed opposite-phase channels
        // can cancel exactly even when separate channel peaks are large.
        if !foldl(samples,true,fn(x)=>fn(silent)=>silent && x==0f64) {
            let bins=axis.spectrum(samples,p.transform,false);
            var i:u32=0;
            for range in p.ranges {
                let level=spectrum.peak(bins,range).peak;
                let prior=peaks.at_or(i,0f64);
                peaks=peaks.set(i,m.max(level,prior));
                i=i+1;
            }
        }
    }
    return peaks.freeze();
}
fn pulse(s:Prepared,lane:Lane,index:u32,level:f64)->List<j.Json> {
    let timing=s.timing;
    let elapsed=if index==timing.count {timing.duration} else {tick(f64_from_u32(index),timing.rate)};
    let point=tc.add(timing.start,elapsed);
    if point.n.negative {return [];}
    let channel=string_concat("stem:",string_concat(s.name,string_concat(":",lane.name)));
    let payload=j.object([v.str("stem",s.name),v.str("signal",lane.name),v.num("level",level)]);
    let fields=[v.num("time",time.seconds(point)),v.str("kind","pulse"),v.str("channel",channel),d.member("value",payload)];
    let n=time.scalar(point.n);
    let q=time.scalar(point.d);
    if !tc.safe_index(n) || !tc.safe_index(q) {return [j.object(fields)];}
    let code=j.object([v.num("numerator",n),v.num("denominator",q)]);
    return [j.object(fields.concat([d.member("timecode",code)]))];
}
fn silent()->kernel.Gate {return kernel.Gate{level:0f64,open:false};}
fn triggerLimit()->String {return "Stem controls exceed the trigger budget";}
record Block {targets:List<f64>,dt:f64,last:Bool,}
fn block(s:Prepared,step:u32)->Block {
    let span=s.timing;
    let frames=audio.frames(s.source);
    let hz=f64_from_u32(s.source.sampleRate);
    let first=v.natural(floor(f64_from_u32(step)*hz/span.rate));
    let last=step+1==span.count;
    let end=if last {frames} else {v.natural(floor(f64_from_u32(step+1)*hz/span.rate))};
    let rms=envelope(s,first,end);
    let bands=s.plan.fold(fn(p)=>bandLevels(s,end,p),fn(u)=>[]);
    let targets=[rms].concat(bands);
    let dt=if last {f64_from_u32(frames)/hz-f64_from_u32(step)/span.rate} else {1f64/span.rate};
    return Block{targets:targets,dt:dt,last:last};
}
record Progress {history:Buffer<kernel.Gate>,events:Buffer<j.Json>,count:u32,}
fn advance(old:Progress,s:Prepared,step:u32)->Progress {
    let signal=block(s,step);
    let offset=step*length(s.lanes);
    var history:Buffer<kernel.Gate>=old.history;
    var events:Buffer<j.Json>=old.events;
    var count:u32=old.count;
    var i:u32=0;
    for lane in s.lanes {
        let prior=history.at_or(offset+i,silent());
        let target=signal.targets.at_or(i,0f64);
        let gate=kernel.follow(lane.follower,prior.level,target,prior.open,s.timing.rate,signal.dt,signal.last);
        history=history.push(gate);
        if !prior.open && gate.open {
            for row in pulse(s,lane,step+1,gate.level) {events=events.push(row);count=count+1;}
        }
        i=i+1;
    }
    return Progress{history:history,events:events,count:count};
}
fn analyze(s:Prepared,budget:u32)->Result<Analysis,String> {
    var state:Progress=Progress{history:buffer_fill(length(s.lanes),silent()),events:Buffer.empty(),count:0};
    var step:u32=0;
    // Each stem has at most six million stored lane values. Iterate in
    // blocks without allocating a separate index list for the full track.
    while step<s.timing.count && state.count<=budget limit 92 {
        let stop=step+65536;
        while step<s.timing.count && step<stop && state.count<=budget limit 65536 {
            state=advance(state,s,step);
            step=step+1;
        }
    }
    if state.count>budget {return Err(triggerLimit());}
    let track=Track{name:s.name,timing:s.timing,lanes:s.lanes,history:state.history.freeze()};
    return Ok(Analysis{track:track,pulses:state.events.freeze()});
}
record Bundle {tracks:List<Track>,pulses:List<j.Json>,}
fn analyzeAll(prepared:List<Prepared>)->Result<Bundle,String> {
    var tracks:Buffer<Track>=Buffer.empty();
    var events:Buffer<j.Json>=Buffer.empty();
    var count:u32=0;
    var error:String="";
    for stem in prepared {
        if error=="" {
            let analysis=analyze(stem,65536-count);
            error=analysis.fold(fn(x)=>"",fn(e)=>e);
            for row in analysis.fold(fn(x)=>[x],fn(e)=>[]) {
                tracks=tracks.push(row.track);
                count=count+length(row.pulses);
                for event in row.pulses {events=events.push(event);}
            }
        }
    }
    if error!="" {return Err(error);}
    return Ok(Bundle{tracks:tracks.freeze(),pulses:events.freeze()});
}
pub fn stemControls(stems:List<assets.Asset>,settings:j.Json,rate:f64)->Result<Bank,String> {
    let prepared=prepareAll(stems,settings,rate)?;
    let bundle=analyzeAll(prepared)?;
    let source=input.document(j.object([]),bundle.pulses);
    let playback=replay.inputReplay(source)?;
    return Ok(Bank{tracks:bundle.tracks,rate:v.natural(rate),replay:playback,recording:playback.source});
}
record Cursor {index:u32,tail:f64,}
fn numeric(span:Timing,seconds:f64)->Cursor {
    if seconds>=span.endSeconds {return Cursor{index:span.count,tail:m.max(0f64,seconds-span.endSeconds)};}
    let point=kernel.step(seconds,span.startSeconds,span.rate);
    var index:f64=point.index;
    if point.check {
        let boundary=time.seconds(tc.add(span.start,tick(index,span.rate)));
        if seconds<boundary {index=index-1f64;}
    }
    return Cursor{index:v.natural(m.min(f64_from_u32(span.count),m.max(0f64,index))),tail:0f64};
}
fn exact(span:Timing,at:tc.Ratio)->Cursor {
    let elapsed=tc.sub(at,span.start);
    if tc.compare(elapsed,span.duration)>=0f64 {
        return Cursor{index:span.count,tail:m.max(0f64,time.seconds(tc.sub(elapsed,span.duration)))};
    }
    let index=tc.round_down(tc.mul(elapsed,time.number(span.rate)));
    return Cursor{index:v.natural(m.min(f64_from_u32(span.count),m.max(0f64,time.scalar(index)))),tail:0f64};
}
fn signals(track:Track,seconds:f64,point:Option<tc.Ratio>)->j.Member {
    let cursor=point.fold(fn(t)=>exact(track.timing,t),fn(u)=>numeric(track.timing,seconds));
    let begin=cursor.index*length(track.lanes);
    var bands:Buffer<j.Member>=Buffer.empty();
    var gates:Buffer<j.Member>=Buffer.empty();
    var level:f64=0f64;
    var i:u32=0;
    for lane in track.lanes {
        let prior=track.history.at_or(begin+i,silent());
        let gate=kernel.release(lane.follower,prior.level,prior.open,cursor.tail);
        if i==0 {level=gate.level;} else {bands=bands.push(v.num(lane.name,gate.level));}
        gates=gates.push(v.flag(lane.name,gate.open));
        i=i+1;
    }
    return d.member(track.name,j.object([v.num("envelope",level),d.member("bands",j.object(bands.freeze())),
        d.member("gates",j.object(gates.freeze()))]));
}
pub fn sample(bank:Bank,options:replay.Options)->Result<Sample,String> {
    let heard=replay.sample(bank.replay,options)?;
    let seconds=v.value(heard.report,"sampleTime");
    let point:Option<tc.Ratio>=options.timing.take.fold(fn(t)=>Some(tc.sub(clock.takeBoundary(t,false),clock.point(options.offset))),fn(u)=>None);
    let value=j.object(bank.tracks.map(fn(track)=>signals(track,seconds,point)));
    return Ok(Sample{value:value,events:heard.pulses,recording:bank.recording,report:d.overlay(heard.report,[v.whole("rate",bank.rate)])});
}
record Cached {sources:List<assets.Asset>,settings:j.Json,rate:f64,bank:Bank,}
record Instance {prior:Option<Cached>,}
record Evaluation {state:Instance,outputs:Sample,}
pub fn instantiate()->Instance {return Instance{prior:None};}
pub fn clear(state:Instance)->Instance {return instantiate();}
fn compiled(state:Instance,stems:List<assets.Asset>,settings:j.Json,rate:f64)->Result<Bank,String> {
    if state.prior.fold(fn(x)=>x.rate==rate && x.settings==settings && x.sources==stems,fn(u)=>false) {
        return state.prior.fold(fn(x)=>Ok(x.bank),fn(u)=>Err("Invalid analysis cache"));
    }
    return stemControls(stems,settings,rate);
}
pub fn evaluate(state:Instance,stems:List<assets.Asset>,settings:j.Json,rate:f64,options:replay.Options,ctx:clock.Context)->Result<Evaluation,String> {
    let bank=compiled(state,stems,settings,rate)?;
    let outputs=sample(bank,replay.Options{..options,timing:clock.mediaTime(options.timing,ctx)})?;
    let next=Cached{sources:stems,settings:settings,rate:rate,bank:bank};
    return Ok(Evaluation{state:Instance{prior:Some(next)},outputs:outputs});
}
