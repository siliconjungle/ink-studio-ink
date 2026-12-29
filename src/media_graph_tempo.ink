module Studio.MediaGraphTempo;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portmusic_clock.ink" as meter;
import "animation_timecode.ink" as tc;
import "media_graph_clock.ink" as clock;
import "media_graph_records.ink" as v;
import "media_graph_time.ink" as time;

// Musical addresses, take boundaries and gate offsets share one rational
// clock. Public samples in seconds also keep the caller's rounded value.
record Segment {
    beat:f64,at:tc.Ratio,start:tc.Ratio,wall:f64,tempo:tc.Ratio,swing:tc.Ratio,
    duration:tc.Ratio,first:tc.Ratio,second:tc.Ratio,
}
record TempoMap {beats:f64,bars:f64,initial:Segment,rows:List<Segment>,}
fn checked(raw:j.Json,lo:f64,hi:f64,label:String)->Result<tc.Ratio,String> {
    let x=time.read(raw)?;
    if tc.compare(x,time.number(lo))<0f64 || tc.compare(x,time.number(hi))>0f64 {
        return Err(string_concat("Invalid musical ",label));
    }
    return Ok(x);
}
fn segment(beat:f64,start:tc.Ratio,bpm:tc.Ratio,swing:tc.Ratio)->Segment {
    let two=time.number(2f64);
    return Segment{beat:beat,at:time.number(beat),start:start,wall:time.seconds(start),tempo:bpm,swing:swing,
        duration:tc.div(time.number(60f64),bpm),first:tc.mul(two,swing),second:tc.mul(two,tc.sub(time.number(1f64),swing))};
}
record Build {rows:List<Segment>,prior:Segment,lastBeat:f64,}
fn next(s:Build,change:j.Json)->Result<Build,String> {
    let beat=v.value(change,"beat");
    if !v.only(change,["beat","tempo","swing"]) || !v.integer(beat,0f64,1e9f64) || beat<=s.lastBeat ||
        (!d.has(change,"tempo") && !d.has(change,"swing")) {
        return Err("Tempo changes need increasing whole beats and a tempo or swing value");
    }
    let prev=s.prior;
    let start=tc.add(prev.start,tc.mul(time.number(beat-prev.beat),prev.duration));
    if !v.range(time.seconds(start),-1e9f64,1e9f64) {return Err("Tempo change exceeds the musical time range");}
    let bpm=(if d.has(change,"tempo") {checked(d.get(change,"tempo"),1f64,1000f64,"tempo")} else {Ok(prev.tempo)})?;
    let swing=(if d.has(change,"swing") {checked(d.get(change,"swing"),0.05f64,0.95f64,"swing")} else {Ok(prev.swing)})?;
    let row=segment(beat,start,bpm,swing);
    return Ok(Build{rows:if beat==0f64 {[row]} else {s.rows.concat([row])},prior:row,lastBeat:beat});
}
pub fn compile(raw:j.Json)->Result<TempoMap,String> {
    if !v.only(raw,["tempo","beatsPerBar","barsPerPhrase","swing","origin","changes"]) {
        return Err("Expected a musical tempo map");
    }
    let beats=v.read(raw,"beatsPerBar",4f64);
    let bars=v.read(raw,"barsPerPhrase",4f64);
    let changes=v.field(raw,"changes",j.array([]));
    if !v.integer(beats,1f64,32f64) || !v.integer(bars,1f64,64f64) ||
        !v.isArray(changes) || length(v.items(changes))>512 {return Err("Invalid musical meter or tempo map length");}
    let origin=checked(v.field(raw,"origin",j.number("0")),-1e9f64,1e9f64,"origin")?;
    let tempo=checked(v.field(raw,"tempo",j.number("120")),1f64,1000f64,"tempo")?;
    let swing=checked(v.field(raw,"swing",j.number("0.5")),0.05f64,0.95f64,"swing")?;
    let first=segment(0f64,origin,tempo,swing);
    let seed:Result<Build,String>=Ok(Build{rows:[first],prior:first,lastBeat:-1f64});
    let built=foldl(v.items(changes),seed,fn(row)=>fn(out)=>out.fold(fn(s)=>next(s,row),fn(e)=>Err(e)))?;
    return Ok(TempoMap{beats:beats,bars:bars,initial:built.rows.at_or(0,first),rows:built.rows});
}
pub fn isPosition(raw:j.Json)->Bool {
    return meter.position(d.object(raw),d.has(raw,"beat"),d.has(raw,"bar"),d.has(raw,"phrase"));
}
fn latest(c:TempoMap,point:tc.Ratio,numeric:Option<f64>,atBeat:Bool)->Segment {
    var s:meter.Search=meter.start(length(c.rows));
    while s.lo<s.hi limit 10 {
        let row=c.rows.at_or(s.mid,c.initial);
        let reached=numeric.fold(fn(x)=>x>=row.wall,fn(u)=>tc.compare(point,if atBeat {row.at} else {row.start})>=0f64);
        s=meter.advance(s,reached);
    }
    return c.rows.at_or(s.lo-1,c.initial);
}
fn whole(x:tc.Ratio)->tc.Ratio {return tc.Ratio{n:tc.round_down(x),d:tc.positive([1])};}
fn beatTime(c:TempoMap,beat:tc.Ratio)->tc.Ratio {
    let row=latest(c,beat,None,true);
    let index=whole(beat);
    let fraction=tc.sub(beat,index);
    let half=time.number(0.5f64);
    let played=if tc.compare(fraction,half)<=0f64 {tc.mul(fraction,row.first)}
        else {tc.add(row.swing,tc.mul(tc.sub(fraction,half),row.second))};
    return tc.add(row.start,tc.mul(tc.add(tc.sub(index,row.at),played),row.duration));
}
pub fn resolve(c:TempoMap,pos:j.Json)->Result<tc.Ratio,String> {
    if !isPosition(pos) || !v.only(pos,["beat","bar","phrase","offset"]) {
        return Err("Musical positions need a beat, bar, or phrase address");
    }
    let local=checked(v.field(pos,"beat",j.number("0")),0f64,1e9f64,"beat")?;
    let bar=v.read(pos,"bar",0f64);
    let phrase=v.read(pos,"phrase",0f64);
    let addr=meter.address(c.beats,c.bars,bar,phrase,d.has(pos,"bar"),d.has(pos,"phrase"));
    if !v.integer(bar,0f64,addr.lastBar) || !v.integer(phrase,0f64,1e9f64) ||
        (addr.width!=0f64 && tc.compare(local,time.number(addr.width))>=0f64) {
        return Err("Musical bar, phrase or local beat is outside its range");
    }
    let absolute=tc.add(time.number(addr.base),local);
    if tc.compare(absolute,time.number(1e9f64))>0f64 {return Err("Musical address exceeds the beat range");}
    let offset=checked(v.field(pos,"offset",j.number("0")),-1e9f64,1e9f64,"offset")?;
    let point=tc.add(beatTime(c,absolute),offset);
    if !v.range(time.seconds(point),-1e9f64,1e9f64) {return Err("Musical address exceeds the time range");}
    return Ok(point);
}
pub fn point(c:TempoMap,raw:j.Json)->Result<tc.Ratio,String> {
    return if isPosition(raw) {resolve(c,raw)} else {time.read(raw)};
}
record Coordinate {index:tc.Ratio,swung:tc.Ratio,row:Segment,}
fn coordinate(c:TempoMap,instant:tc.Ratio,numeric:Option<f64>)->Coordinate {
    let row=latest(c,instant,numeric,false);
    let linear=tc.add(row.at,tc.div(tc.sub(instant,row.start),row.duration));
    var index:tc.Ratio=whole(linear);
    var fraction:tc.Ratio=tc.sub(linear,index);
    if numeric!=None {
        // Numeric seconds can round down from the exact instant of a beat.
        // Never apply this repair to an exact take or an authored fraction.
        let value=numeric.fold(fn(x)=>x,fn(u)=>0f64);
        let fix=meter.correction(time.seconds(linear),value,time.seconds(row.duration));
        if fix.possible && value==time.seconds(beatTime(c,time.number(fix.rounded))) {
            index=time.number(fix.rounded);
            fraction=time.number(0f64);
        }
    }
    let swung=if tc.compare(fraction,row.swing)<=0f64 {tc.div(fraction,row.first)}
        else {tc.add(time.number(0.5f64),tc.div(tc.sub(fraction,row.swing),row.second))};
    return Coordinate{index:index,swung:swung,row:row};
}
pub fn offsetBeats(c:TempoMap,start:tc.Ratio,beats:j.Json)->Result<tc.Ratio,String> {
    let offset=checked(beats,0f64,1e9f64,"beat offset")?;
    let at=coordinate(c,start,None);
    return Ok(beatTime(c,tc.add(tc.add(at.index,at.swung),offset)));
}
record Sample {time:f64,beat:f64,beatInBar:f64,bar:f64,barInPhrase:f64,phrase:f64,tempo:f64,swing:f64,}
fn samplePoint(c:TempoMap,instant:tc.Ratio,numeric:Option<f64>)->Result<Sample,String> {
    let at=coordinate(c,instant,numeric);
    let beat=time.seconds(tc.add(at.index,at.swung));
    if !v.range(beat,-1e9f64,1e9f64) {return Err("Musical clock exceeds its beat range");}
    let position=meter.meter(time.scalar(at.index.n),c.beats,c.bars,time.seconds(at.swung));
    return Ok(Sample{time:numeric.fold(fn(x)=>x,fn(u)=>time.seconds(instant)),beat:beat,beatInBar:position.beatInBar,
        bar:position.bar,barInPhrase:position.barInPhrase,phrase:position.phrase,tempo:time.seconds(at.row.tempo),swing:time.seconds(at.row.swing)});
}
pub fn sample(c:TempoMap,raw:j.Json)->Result<Sample,String> {
    let instant=checked(raw,-1e9f64,1e9f64,"time")?;
    let x=d.number(raw);
    return samplePoint(c,instant,if is_finite(x) {Some(x)} else {None});
}
fn at(c:TempoMap,options:j.Json,ctx:clock.Context)->Result<Sample,String> {
    if ctx.take!=None && !d.has(options,"time") {
        let frame=clock.clock(clock.Options{..clock.defaults(),take:ctx.take})?;
        return ctx.take.fold(fn(t)=>samplePoint(c,clock.takeBoundary(t,false),None),fn(u)=>Err("Expected a valid take frame"));
    }
    let value=d.get(options,"time");
    if value!=j.null() {return sample(c,value);}
    if !v.range(ctx.time,-1e9f64,1e9f64) {return Err("Invalid musical time");}
    return samplePoint(c,time.number(ctx.time),Some(ctx.time));
}
record Cached {raw:j.Json,clock:TempoMap,}
record Instance {prior:Option<Cached>,}
record Outputs {value:Sample,beat:f64,bar:f64,phrase:f64,}
record Evaluation {state:Instance,outputs:Outputs,}
pub fn instantiate()->Instance {return Instance{prior:None};}
fn compiled(state:Instance,raw:j.Json)->Result<TempoMap,String> {
    if state.prior.fold(fn(s)=>s.raw==raw,fn(u)=>false) {
        return state.prior.fold(fn(s)=>Ok(s.clock),fn(u)=>Err("Invalid clock state"));
    }
    return compile(raw);
}
pub fn evaluate(state:Instance,raw:j.Json,options:j.Json,ctx:clock.Context)->Result<Evaluation,String> {
    if !d.object(options) {return Err("Expected graph clock settings");}
    let c=compiled(state,raw)?;
    let value=at(c,options,ctx)?;
    let outputs=Outputs{value:value,beat:value.beat,bar:value.bar,phrase:value.phrase};
    return Ok(Evaluation{state:Instance{prior:Some(Cached{raw:raw,clock:c})},outputs:outputs});
}
fn item(c:TempoMap,row:j.Json)->Result<j.Json,String> {
    if !d.object(row) {return Err("Musical items need named fields");}
    let position=d.get(row,"time");
    if !isPosition(position) {return Ok(row);}
    let instant=resolve(c,position)?;
    let seconds=time.seconds(instant);
    if seconds<0f64 {return Err("Resolved musical items need nonnegative time");}
    return Ok(d.overlay(row,[v.num("time",seconds)]));
}
record Resolved {value:List<j.Json>,}
pub fn resolveItems(raw:j.Json,items:List<j.Json>)->Result<Resolved,String> {
    let c=compile(raw)?;
    if length(items)>10000 {return Err("Expected a bounded array of musical items");}
    var values:Buffer<j.Json>=Buffer.empty();
    var error:String="";
    for row in items {
        if error=="" {
            let result=item(c,row);
            error=result.fold(fn(x)=>"",fn(e)=>e);
            values=values.push(result.fold(fn(x)=>x,fn(e)=>j.null()));
        }
    }
    if error!="" {return Err(error);}
    return Ok(Resolved{value:values.freeze()});
}
