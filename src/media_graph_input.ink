module Studio.MediaGraphInput;
import "std:json" as j;
import "media_graph_records.ink" as v;
import "media_graph_clock.ink" as clock;
import "media_graph_time.ink" as time;
import "animation_timecode.ink" as tc;
import "portauthor_document.ink" as d;
import "portmedia_core.ink" as kernel;

record Event {row:j.Json,point:tc.Ratio,seconds:f64,channel:String,pulse:Bool,}
record Recording {initial:j.Json,events:List<Event>,}
record Recorder {initial:j.Json,events:List<Event>,channels:List<String>,}
record Batch {state:Recorder,rows:List<j.Json>,}
record Written {state:Recorder,value:j.Json,}
record Output {value:j.Json,}
record Edited {value:j.Json,events:List<j.Json>,}
fn format()->String {return "ink-studio/input-recording";}
fn invalidControl()->String {return "Input values need bounded finite JSON data";}
fn named(row:j.Json,limit:u32)->Bool {
    let fields=d.fields(row);
    return d.object(row) && length(fields)<=limit && foldl(fields,true,fn(x)=>fn(ok)=>ok && clock.id(x.key));
}
fn primitive(x:j.Json)->Bool {
    return x==j.null() || v.boolean(x) || is_finite(d.number(x)) ||
        (v.isString(x) && string_byte_len(v.string(x))<=12288 && v.units(v.string(x))<=4096);
}
pub fn control(value:j.Json)->Bool {
    var layer:List<j.Json>=[value];
    var ok:Bool=true;
    for depth in 0..9 {
        var next:Buffer<j.Json>=Buffer.empty();
        for x in layer {
            if ok && !primitive(x) {
                if depth==8 {ok=false;} else {
                    if v.isArray(x) && length(v.items(x))<=64 {
                        for item in v.items(x) {next=next.push(item);}
                    } else {
                        if named(x,64) {
                            for pair in d.fields(x) {next=next.push(pair.value);}
                        } else {ok=false;}
                    }
                }
            }
        }
        layer=next.freeze();
    }
    return ok;
}
fn initialState(raw:j.Json)->Result<j.Json,String> {
    if !named(raw,1024) {return Err("A recording needs bounded named input channels");}
    if !foldl(d.fields(raw),true,fn(pair)=>fn(ok)=>ok && control(pair.value)) {return Err(invalidControl());}
    return Ok(raw);
}
fn eventValue(raw:j.Json,pulse:Bool)->Result<j.Json,String> {
    if !pulse && !d.has(raw,"value") {return Err(invalidControl());}
    let value=v.field(raw,"value",j.boolean(true));
    if !control(value) {return Err(invalidControl());}
    return Ok(value);
}
fn eventAt(raw:j.Json,coordinate:j.Json,point:tc.Ratio)->Result<Event,String> {
    let at=time.seconds(point);
    let exact=d.object(coordinate);
    let same= !d.has(raw,"timecode") || (!exact && v.value(raw,"time")==d.number(coordinate));
    let name=d.text(raw,"channel");
    let kind=v.string(v.field(raw,"kind",j.text("set")));
    if !clock.id(name) || !kernel.valid_event(at,exact,same,v.value(raw,"time")==at,kind) {
        return Err("An input event needs seconds, a named channel and a set or pulse kind");
    }
    let value=eventValue(raw,kind=="pulse")?;
    let fields=[v.num("time",at),v.str("channel",name),v.str("kind",kind),d.member("value",value)];
    let row=j.object(if exact {fields.concat([d.member("timecode",coordinate)])} else {fields});
    return Ok(Event{row:row,point:point,seconds:at,channel:name,pulse:kind=="pulse"});
}
pub fn event(raw:j.Json)->Result<Event,String> {
    let coordinate=v.field(raw,"timecode",d.get(raw,"time"));
    let point=time.read(coordinate)?;
    return eventAt(raw,coordinate,point);
}
pub fn blank()->Event {
    return Event{row:j.null(),point:time.number(0f64),seconds:0f64,channel:"",pulse:false};
}
fn readEvents(values:List<j.Json>)->Result<List<Event>,String> {
    var rows:Buffer<Event>=Buffer.empty();
    var error:String="";
    for value in values {
        if error=="" {
            let checked=event(value);
            error=checked.fold(fn(x)=>"",fn(e)=>e);
            if error=="" {rows=rows.push(checked.fold(fn(x)=>x,fn(e)=>blank()));}
        }
    }
    if error!="" {return Err(error);}
    return Ok(rows.freeze());
}
fn channels(before:List<String>,rows:List<Event>)->Result<List<String>,String> {
    var names:List<String>=before;
    for row in rows {
        if length(names)<=1024 && !v.inSet(row.channel,names) {names=names.concat([row.channel]);}
    }
    if length(names)>1024 {return Err("Input recording exceeds its channel budget");}
    return Ok(names);
}
fn ordered(initial:j.Json,events:List<Event>)->Recording {
    let indices=time.order(events.map(fn(x)=>x.point));
    let fallback=blank();
    return Recording{initial:initial,events:indices.map(fn(i)=>events.at_or(i,fallback))};
}
pub fn document(initial:j.Json,events:List<j.Json>)->j.Json {
    return j.object([v.str("format",format()),v.whole("version",1),d.member("initial",initial),v.entries("events",events)]);
}
pub fn serialize(take:Recording)->j.Json {return document(take.initial,take.events.map(fn(x)=>x.row));}
pub fn prepare(raw:j.Json)->Result<Recording,String> {
    let values=d.get(raw,"events");
    if (d.has(raw,"format") && (d.text(raw,"format")!=format() || v.value(raw,"version")!=1f64)) ||
        v.read(raw,"version",1f64)!=1f64 || !v.isArray(values) || length(v.items(values))>100000 {
        return Err("Invalid version 1 input recording");
    }
    let start=initialState(v.field(raw,"initial",j.object([])))?;
    let events=readEvents(v.items(values))?;
    let checked=channels(d.fields(start).map(fn(x)=>x.key),events)?;
    return Ok(ordered(start,events));
}
pub fn recording(raw:j.Json)->Result<j.Json,String> {
    let take=prepare(raw)?;
    return Ok(serialize(take));
}
pub fn inputRecording(initial:j.Json,events:List<j.Json>)->Result<Output,String> {
    let value=recording(document(initial,events))?;
    return Ok(Output{value:value});
}

// An append returns a successor only after every value and the union of
// channel names pass validation. Append order differs from snapshot order.
pub fn recorder(initial:j.Json)->Result<Recorder,String> {
    let start=initialState(initial)?;
    return Ok(Recorder{initial:start,events:[],channels:d.fields(start).map(fn(pair)=>pair.key)});
}
pub fn appendBatch(state:Recorder,values:List<j.Json>)->Result<Batch,String> {
    if !kernel.within(f64_from_u32(length(state.events)),f64_from_u32(length(values)),0f64,0f64) {
        return Err("Input recording exceeds its event budget");
    }
    let events=readEvents(values)?;
    let names=channels(state.channels,events)?;
    let next=Recorder{..state,events:state.events.concat(events),channels:names};
    return Ok(Batch{state:next,rows:events.map(fn(x)=>x.row)});
}
pub fn append(state:Recorder,value:j.Json)->Result<Written,String> {
    let batch=appendBatch(state,[value])?;
    return Ok(Written{state:batch.state,value:batch.rows.at_or(0,j.null())});
}
pub fn snapshot(state:Recorder)->j.Json {return serialize(ordered(state.initial,state.events));}

fn moved(current:j.Json,change:j.Json)->Result<Event,String> {
    let keep=v.omit(current,["time","timecode"]);
    let next=d.overlay(keep,d.fields(change));
    if !d.has(change,"time") && d.has(change,"timecode") {
        let coordinate=d.get(change,"timecode");
        let point=time.read(coordinate)?;
        return eventAt(d.overlay(next,[v.num("time",time.seconds(point))]),coordinate,point);
    }
    return event(next);
}
fn mask(row:j.Json)->u32 {
    if !v.only(row,["time","timecode","value","event"]) {return 32;}
    return choose(d.has(row,"time"),1,0)+choose(d.has(row,"timecode"),2,0)+
        choose(d.has(row,"value"),8,0)+choose(d.has(row,"event"),16,0);
}
record Update {added:Bool,value:j.Json,}
fn update(change:j.Json,current:j.Json)->Result<Update,String> {
    if !d.object(change) {return Err("Input edits need named operation records");}
    let fields=v.omit(change,["op","index"]);
    let op=kernel.edit(d.text(change,"op"),current!=j.null(),mask(fields),false);
    if op==1 && !d.has(change,"index") && d.object(d.get(fields,"event")) {
        let added=event(d.get(fields,"event"))?;
        return Ok(Update{added:true,value:added.row});
    }
    if op==2 {
        let next=moved(current,fields)?;
        return Ok(Update{added:false,value:next.row});
    }
    if op==3 {
        let next=event(d.overlay(current,d.fields(fields)))?;
        return Ok(Update{added:false,value:next.row});
    }
    if op==4 {return Ok(Update{added:false,value:j.null()});}
    return Err("Invalid input recording edit or row index");
}
fn apply(events:List<j.Json>,changes:List<j.Json>)->Result<List<j.Json>,String> {
    var rows:Buffer<j.Json>=Buffer.empty();
    for row in events {rows=rows.push(row);}
    var added:Buffer<j.Json>=Buffer.empty();
    var error:String="";
    for change in changes {
        if error=="" {
            let index=v.value(change,"index");
            let slot=if v.integer(index,0f64,f64_from_u32(length(events))-1f64) {v.natural(index)} else {length(events)};
            let result=update(change,rows.at_or(slot,j.null()));
            error=result.fold(fn(x)=>"",fn(e)=>e);
            if error=="" {
                let next=result.fold(fn(x)=>x,fn(e)=>Update{added:false,value:j.null()});
                if next.added {added=added.push(next.value);} else {rows=rows.set(slot,next.value);}
            }
        }
    }
    if error!="" {return Err(error);}
    return Ok(rows.freeze().filter(fn(x)=>x!=j.null()).concat(added.freeze()));
}
pub fn editRecording(source:j.Json,edits:List<j.Json>)->Result<j.Json,String> {
    if length(edits)>100000 {return Err("Expected a bounded input edit list");}
    let baseline=recording(source)?;
    let events=apply(v.rows(baseline,"events"),edits)?;
    return recording(document(d.get(baseline,"initial"),events));
}
pub fn inputEditRecording(source:j.Json,edits:List<j.Json>)->Result<Edited,String> {
    let value=editRecording(source,edits)?;
    return Ok(Edited{value:value,events:v.rows(value,"events")});
}
