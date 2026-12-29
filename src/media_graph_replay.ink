module Studio.MediaGraphReplay;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "media_graph_records.ink" as v;
import "media_graph_input.ink" as input;
import "media_graph_time.ink" as time;
import "media_graph_clock.ink" as clock;
import "animation_timecode.ink" as tc;
import "portmedia_core.ink" as kernel;

record Track {name:String,events:List<input.Event>,}
record Replay {source:j.Json,take:input.Recording,tracks:List<Track>,}
record Options {timing:clock.Options,offset:clock.Position,from:Option<clock.Position>,}
record Point {seconds:f64,exact:Option<tc.Ratio>,}
record Interval {frame:clock.Frame,at:Point,first:Point,last:Point,aligned:Bool,span:Bool,}
record Sample {value:j.Json,events:List<j.Json>,pulses:List<j.Json>,report:j.Json,}
pub fn defaults()->Options {return Options{timing:clock.defaults(),offset:clock.seconds(0f64),from:None};}
pub fn inputReplay(raw:j.Json)->Result<Replay,String> {
    let take=input.prepare(raw)?;
    let sets=take.events.filter(fn(x)=>!x.pulse);
    var names:List<String>=[];
    for row in sets {
        if !v.inSet(row.channel,names) {names=names.concat([row.channel]);}
    }
    let tracks=names.map(fn(name)=>Track{name:name,events:sets.filter(fn(x)=>x.channel==name)});
    return Ok(Replay{source:input.serialize(take),take:take,tracks:tracks});
}
fn seconds(value:f64)->Point {return Point{seconds:value,exact:None};}
fn exact(value:tc.Ratio)->Point {return Point{seconds:time.seconds(value),exact:Some(value)};}
fn invalid()->String {return "Invalid input replay offset or interval";}
fn exactInterval(o:Options,frame:clock.Frame,take:clock.Take)->Result<Interval,String> {
    let offset=clock.point(o.offset);
    let start=tc.sub(clock.takeBoundary(take,false),offset);
    let end=tc.sub(clock.takeBoundary(take,true),offset);
    let from=o.from.fold(fn(x)=>tc.sub(clock.point(x),offset),fn(u)=>start);
    if length(from.d.digits)==0 || tc.compare(from,start)>0f64 {return Err(invalid());}
    return Ok(Interval{frame:frame,at:exact(start),first:exact(from),last:exact(if o.from==None {end} else {start}),
        aligned:o.timing.frame!=None,span:o.from==None});
}
fn interval(o:Options)->Result<Interval,String> {
    let frame=clock.clock(o.timing)?;
    if !clock.validPosition(o.offset) {return Err(invalid());}
    if o.timing.take!=None {return o.timing.take.fold(fn(t)=>exactInterval(o,frame,t),fn(u)=>Err(invalid()));}
    let offset=o.offset.seconds;
    let aligned=o.timing.frame!=None;
    let at=(if aligned {frame.start} else {clock.now(o.timing)})-offset;
    if o.offset.exact!=None || o.from.fold(fn(x)=>x.exact!=None || !clock.validPosition(x) || x.seconds>at+offset,fn(u)=>false) {
        return Err(invalid());
    }
    let first=o.from.fold(fn(x)=>x.seconds,fn(u)=>frame.start);
    return Ok(Interval{frame:frame,at:seconds(at),first:seconds(first-offset),
        last:seconds(if o.from==None {frame.end-offset} else {at}),aligned:aligned,span:o.from==None});
}
fn earlier(row:input.Event,at:Point,aligned:Bool,inclusive:Bool)->Bool {
    if at.exact==None {return kernel.before(row.seconds,at.seconds,aligned,inclusive);}
    let delta=at.exact.fold(fn(x)=>tc.compare(row.point,x),fn(u)=>0f64);
    return delta<0f64 || (delta==0f64 && inclusive);
}
fn seek(events:List<input.Event>,at:Point,inclusive:Bool,aligned:Bool)->u32 {
    var a:u32=0;
    var b:u32=length(events);
    let blank=input.blank();
    while a<b limit 32 {
        let mid=quot_or(a+b,2,0);
        if earlier(events.at_or(mid,blank),at,aligned,inclusive) {a=mid+1;} else {b=mid;}
    }
    return a;
}
fn state(replay:Replay,window:Interval)->j.Json {
    var changes:Buffer<j.Member>=Buffer.empty();
    for track in replay.tracks {
        let pos=seek(track.events,window.at,true,window.aligned);
        if pos>0 {
            let row=track.events.at_or(pos-1,input.blank()).row;
            changes=changes.push(d.member(track.name,d.get(row,"value")));
        }
    }
    return d.overlay(replay.take.initial,changes.freeze());
}
fn report(window:Interval)->j.Json {
    let frame=window.frame;
    return j.object([v.num("frame",frame.frame),v.num("fps",frame.fps),v.num("start",frame.start),
        v.num("end",frame.end),v.num("sampleTime",window.at.seconds)]);
}
pub fn sample(replay:Replay,o:Options)->Result<Sample,String> {
    let window=interval(o)?;
    let events=replay.take.events;
    // Frame requests own [start,end). Explicit ranges own (from,at].
    let first=seek(events,window.first,!window.span,window.span);
    let last=seek(events,window.last,!window.span,window.span);
    let selected=events.take(last).drop(first);
    return Ok(Sample{value:state(replay,window),events:selected.map(fn(x)=>x.row),
        pulses:selected.filter(fn(x)=>x.pulse).map(fn(x)=>x.row),report:report(window)});
}
record Cached {raw:j.Json,replay:Replay,}
record Instance {prior:Option<Cached>,}
record Evaluation {state:Instance,outputs:Sample,}
pub fn instantiate()->Instance {return Instance{prior:None};}
fn compiled(instance:Instance,source:j.Json)->Result<Replay,String> {
    if instance.prior.fold(fn(x)=>x.raw==source,fn(u)=>false) {
        return instance.prior.fold(fn(x)=>Ok(x.replay),fn(u)=>Err("Invalid replay state"));
    }
    return inputReplay(source);
}
pub fn evaluate(instance:Instance,source:j.Json,o:Options,ctx:clock.Context)->Result<Evaluation,String> {
    let replay=compiled(instance,source)?;
    let outputs=sample(replay,Options{..o,timing:clock.mediaTime(o.timing,ctx)})?;
    return Ok(Evaluation{state:Instance{prior:Some(Cached{raw:source,replay:replay})},outputs:outputs});
}
