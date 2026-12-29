module Studio.MediaGraphPads;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "media_graph_catalog.ink" as catalog;
import "media_graph_records.ink" as v;
import "media_graph_time.ink" as time;
import "media_graph_tempo.ink" as tempo;
import "animation_timecode.ink" as tc;

pub fn triggerFields()->List<String> {return ["pad","note","velocity","articulation","play"];}
pub fn eventFields()->List<String> {return ["id","time","duration","until"].concat(triggerFields());}
fn send(row:j.Member)->Bool {return v.id(row.key) && v.range(d.number(row.value),0f64,1f64);}
fn validPlay(play:j.Json)->Bool {
    if !v.only(play,["sample","layer","startSample","tune","filter","gate","pan","sends"]) ||
        (d.has(play,"sample") && !v.id(d.text(play,"sample"))) ||
        (d.has(play,"layer") && (!d.has(play,"sample") || !v.id(d.text(play,"layer")))) ||
        !v.integer(v.read(play,"startSample",0f64),0f64,32000000f64) ||
        !v.range(v.read(play,"tune",0f64),-4800f64,4800f64) ||
        !v.range(v.read(play,"pan",0f64),-1f64,1f64) ||
        (d.has(play,"gate") && d.get(play,"gate")!=j.boolean(true)) {return false;}
    if d.has(play,"filter") {
        let filter=d.get(play,"filter");
        if !v.only(filter,["type","hz"]) || !v.inSet(d.text(filter,"type"),["lowpass","highpass"]) ||
            !v.range(v.value(filter,"hz"),20f64,24000f64) {return false;}
    }
    if !d.has(play,"sends") {return true;}
    let sends=d.get(play,"sends");
    return d.object(sends) && length(d.fields(sends))<=12 && foldl(d.fields(sends),true,fn(row)=>fn(ok)=>ok && send(row));
}
pub fn trigger(row:j.Json)->Result<j.Json,String> {
    if (if d.has(row,"pad") {!v.id(d.text(row,"pad"))} else {!d.has(row,"note")}) ||
        (d.has(row,"articulation") && !v.id(d.text(row,"articulation"))) ||
        !v.range(v.read(row,"velocity",0.8f64),0f64,1f64) {return Err("Invalid pad trigger");}
    if d.has(row,"note") {
        let pitch=catalog.pitchOf(d.get(row,"note"))?;
        if floor(pitch)!=pitch {return Err("MIDI pitch must be an integer from 0 to 127");}
    }
    let play=v.field(row,"play",j.object([]));
    if !validPlay(play) {return Err("Invalid per-hit sample, offset, tuning, filter, gate, pan or send");}
    return Ok(play);
}
pub fn rational(raw:j.Json,lo:f64,hi:f64,label:String)->Result<tc.Ratio,String> {
    let exact=time.read(raw)?;
    if !v.range(time.seconds(exact),lo,hi) {return Err(string_concat("Invalid ",label));}
    return Ok(exact);
}
pub fn renderSettings(options:j.Json)->Result<tempo.TempoMap,String> {
    if !v.only(options,["sampleRate","duration","stems","map"]) || !v.integer(v.read(options,"sampleRate",8000f64),8000f64,96000f64) ||
        (d.has(options,"stems") && !v.boolean(d.get(options,"stems"))) {return Err("Invalid pad render options");}
    if d.has(options,"duration") {
        let span=rational(d.get(options,"duration"),0f64,3600f64,"performance duration")?;
        if tc.compare(span,time.number(0f64))<=0f64 {return Err("Performance duration must be positive");}
    }
    return tempo.compile(v.field(options,"map",j.object([])));
}
fn gate(row:j.Json,c:tempo.TempoMap,start:tc.Ratio)->Result<tc.Ratio,String> {
    if d.has(row,"until") {
        let end=tempo.point(c,d.get(row,"until"))?;
        return Ok(tc.sub(end,start));
    }
    return time.read(d.get(row,"duration"));
}
pub fn event(row:j.Json,c:tempo.TempoMap)->Result<tc.Ratio,String> {
    if !v.only(row,eventFields()) || !v.id(v.key(row)) || (d.has(row,"duration") && d.has(row,"until")) {
        return Err("Editable pad events need a unique ID, a time and at most one gate endpoint");
    }
    let play=trigger(row)?;
    let start=tempo.point(c,d.get(row,"time"))?;
    if !v.range(time.seconds(start),0f64,3600f64) {return Err("Pad event is outside the time range");}
    if d.has(row,"until") || d.has(row,"duration") {
        let span=gate(row,c,start)?;
        if tc.compare(span,time.number(0f64))<=0f64 || !v.range(time.seconds(span),0f64,120f64) {
            return Err("Invalid pad event gate");
        }
    } else {
        if d.has(play,"gate") {return Err("A per-hit gate needs a duration or until");}
    }
    return Ok(start);
}
record Performance {events:List<j.Json>,options:j.Json,order:List<u32>,}
record Output {value:j.Json,events:List<j.Json>,options:j.Json,}
pub fn document(rows:List<j.Json>,options:j.Json)->j.Json {
    return j.object([v.entries("events",rows),d.member("options",options)]);
}
pub fn output(doc:j.Json)->Output {return Output{value:doc,events:v.rows(doc,"events"),options:d.get(doc,"options")};}
// Events are published in stable time order without rewriting their authored
// addresses. Keep the permutation for callers attaching per-hit reports.
pub fn performance(rows:List<j.Json>,options:j.Json)->Result<Performance,String> {
    let c=renderSettings(options)?;
    if length(rows)>24576 {return Err("Invalid pad event list");}
    var starts:Buffer<tc.Ratio>=Buffer.empty();
    var error:String="";
    for row in rows {
        if error=="" {
            let result=event(row,c);
            error=result.fold(fn(x)=>"",fn(e)=>e);
            starts=starts.push(result.fold(fn(x)=>x,fn(e)=>time.number(0f64)));
        }
    }
    if error!="" {return Err(error);}
    if !v.distinct(rows.map(fn(row)=>v.key(row))) {return Err("Pad IDs must be unique");}
    let order=time.order(starts.freeze());
    return Ok(Performance{events:order.map(fn(i)=>rows.at_or(i,j.null())),options:options,order:order});
}
pub fn checked(rows:List<j.Json>,options:j.Json)->Result<j.Json,String> {
    let take=performance(rows,options)?;
    return Ok(document(take.events,take.options));
}
pub fn validate(source:j.Json)->Result<j.Json,String> {
    if !v.only(source,["events","options"]) {return Err("Expected an editable pad performance");}
    if !v.isArray(d.get(source,"events")) {return Err("Invalid pad event list");}
    return checked(v.rows(source,"events"),v.field(source,"options",j.object([])));
}
