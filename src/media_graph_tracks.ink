module Studio.MediaGraphTracks;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_records.ink" as keys;
import "portmedia_core.ink" as kernel;
import "animation_timecode.ink" as tc;
import "media_graph_clock.ink" as clock;
import "media_graph_cues.ink" as cues;
import "media_graph_input.ink" as input;
import "media_graph_records.ink" as v;
import "media_graph_time.ink" as time;

record Compiler {limit:f64,scanned:f64,imported:f64,}
record Event {id:String,type:String,cueTrack:String,time:tc.Ratio,kind:String,detail:j.Json,}
record ResultSet {state:Compiler,events:Result<List<Event>,String>,}
record Track {name:String,source:j.Json,musical:Bool,shift:tc.Ratio,channels:List<String>,}
pub fn cueTrackCompiler(limit:f64)->Compiler {return Compiler{limit:limit,scanned:0f64,imported:0f64};}
fn settings(name:String,row:j.Json)->Result<Track,String> {
    if !keys.worldName(name) || !v.only(row,["source","channels","offset"]) {
        return Err(string_concat("Invalid timeline cue track ",name));
    }
    let source=d.get(row,"source");
    let shift=time.read(v.field(row,"offset",j.number("0")))?;
    let musical=d.text(source,"format")=="ink-studio/musical-events";
    if !v.range(time.seconds(shift),-1e9f64,1e9f64) || v.value(source,"version")!=1f64 ||
        !v.isArray(d.get(source,"events")) || (!musical && d.text(source,"format")!="ink-studio/input-recording") {
        return Err("Cue tracks need a portable musical-events or input-recording source and a finite offset");
    }
    let channels=v.rows(row,"channels").map(fn(x)=>v.string(x));
    if d.has(row,"channels") && (musical || length(channels)==0 || length(channels)>256 ||
        !foldl(channels,true,fn(name)=>fn(ok)=>ok && clock.id(name)) || !v.distinct(channels)) {
        return Err("Cue track channels need unique input recording channel names");
    }
    return Ok(Track{name:name,source:source,musical:musical,shift:shift,channels:channels});
}
fn selected(track:Track,row:j.Json)->Bool {
    return track.musical || (d.text(row,"kind")=="pulse" &&
        (length(track.channels)==0 || v.inSet(d.text(row,"channel"),track.channels)));
}
fn sourceDetail(row:j.Json,track:Track)->j.Json {
    let shared=[v.str("cueTrack",track.name),d.member("sourceTime",d.get(row,"time"))];
    let fields=if d.has(row,"timecode") {shared.concat([d.member("sourceTimecode",d.get(row,"timecode"))])} else {shared};
    if !track.musical {return j.object(fields.concat(v.keep(row,["channel","value"])));}
    return j.object(fields.concat([v.str("cueId",v.key(row))]).concat(v.keep(row,["name","detected"])));
}
fn event(track:Track,row:j.Json,index:u32,point:tc.Ratio)->Event {
    let uid=if track.musical {v.key(row)} else {string_concat("pulse-",v.token(f64_from_u32(index)))};
    return Event{id:uid,type:"event",cueTrack:track.name,time:point,kind:if track.musical {"music-cue"} else {"audio-trigger"},
        detail:sourceDetail(row,track)};
}
fn failed(state:Compiler,error:String)->ResultSet {return ResultSet{state:state,events:Err(error)};}
fn exceeded()->String {return "Timeline cue tracks exceed the time or event budget";}
fn importRows(state:Compiler,track:Track,rows:List<j.Json>)->ResultSet {
    var events:Buffer<Event>=Buffer.empty();
    var imported:f64=state.imported;
    var index:u32=0;
    var error:String="";
    for row in rows {
        if error=="" && selected(track,row) {
            let sourceTime=time.read(v.field(row,"timecode",d.get(row,"time")));
            let point=tc.add(sourceTime.fold(fn(x)=>x,fn(e)=>time.number(0f64)),track.shift);
            error=sourceTime.fold(fn(x)=>"",fn(e)=>e);
            if error=="" && !point.n.negative {
                let seconds=time.seconds(point);
                if seconds<=1e9f64 {imported=imported+1f64;}
                if kernel.cue_budget(state.scanned,imported,state.limit,seconds) {
                    events=events.push(event(track,row,index,point));
                } else {error=exceeded();}
            }
        }
        index=index+1;
    }
    let next=Compiler{..state,imported:imported};
    if error!="" {return failed(next,error);}
    return ResultSet{state:next,events:Ok(events.freeze())};
}
fn process(state:Compiler,track:Track)->ResultSet {
    let scanned=state.scanned+f64_from_u32(length(v.rows(track.source,"events")));
    let next=Compiler{..state,scanned:scanned};
    if scanned>100000f64 {return failed(next,"Timeline cue tracks exceed their source event budget");}
    let value=if track.musical {cues.musicalEventTrack(track.source)} else {input.recording(track.source)};
    return value.fold(fn(doc)=>importRows(next,track,v.rows(doc,"events")),fn(e)=>failed(next,e));
}
// A compiler's two counters span every source in every nested sequence.
// Return the updated counters on failure too, including a rejected row.
pub fn cueTrackEvents(state:Compiler,tracks:j.Json)->ResultSet {
    let rows=d.fields(tracks);
    if !d.object(tracks) || length(rows)>32 {return failed(state,"Expected up to 32 named timeline cue tracks");}
    let order=v.order(rows.map(fn(row)=>row.key));
    var result:Buffer<Event>=Buffer.empty();
    var current:Compiler=state;
    var error:String="";
    for i in order {
        if error=="" {
            let entry=rows.at_or(i,d.member("",j.null()));
            let track=settings(entry.key,entry.value);
            let previous=current;
            let checked=track.fold(fn(x)=>process(previous,x),fn(e)=>failed(previous,e));
            current=checked.state;
            error=checked.events.fold(fn(xs)=>"",fn(e)=>e);
            for row in checked.events.fold(fn(xs)=>xs,fn(e)=>[]) {result=result.push(row);}
        }
    }
    if error!="" {return failed(current,error);}
    return ResultSet{state:current,events:Ok(result.freeze())};
}
