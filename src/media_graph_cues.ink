module Studio.MediaGraphCues;
import "std:json" as j;
import "media_graph_records.ink" as v;
import "media_graph_clock.ink" as clock;
import "media_graph_time.ink" as time;
import "media_graph_input.ink" as input;
import "portauthor_document.ink" as d;
import "animation_timecode.ink" as tc;
import "portmedia_core.ink" as kernel;

record Cue {row:j.Json,at:tc.Ratio,}
record Edits {value:j.Json,events:List<j.Json>,timeline:j.Json,recording:j.Json,}
fn format()->String {return "ink-studio/musical-events";}
fn invalid()->String {return "Expected a bounded version 1 musical event track";}
fn descriptor(x:j.Json)->Bool {
    let channel=if d.text(x,"channel")=="mix" {0f64} else {v.value(x,"channel")};
    return v.only(x,["sample","sampleRate","strength","channel"]) &&
        kernel.detected(v.value(x,"sample"),v.value(x,"sampleRate"),v.value(x,"strength"),channel);
}
fn cue(raw:j.Json)->Result<Cue,String> {
    if !v.only(raw,["id","name","time","timecode","detected"]) {return Err("Musical cues need named fields");}
    let id=v.key(raw);
    let name=d.text(raw,"name");
    let code=d.get(raw,"timecode");
    let point=time.read(if code==j.null() {d.get(raw,"time")} else {code})?;
    let seconds=if d.has(raw,"timecode") {time.seconds(point)} else {v.value(raw,"time")};
    let agrees= !d.has(raw,"time") || v.value(raw,"time")==seconds;
    if !clock.id(id) || string_find(id,":",0)!=None || !v.clean(name,128) ||
        !kernel.valid_cue(seconds,agrees,v.units(name)) || (d.has(raw,"timecode") && !d.object(code)) {
        return Err("Musical cues need a unique ID, name, and nonnegative time");
    }
    if d.has(raw,"detected") && !descriptor(d.get(raw,"detected")) {return Err("Invalid transient detection metadata");}
    let fields=[v.str("id",id),v.str("name",name),v.num("time",seconds)];
    let row=j.object(fields.concat(v.keep(raw,["timecode"])).concat(v.keep(raw,["detected"])));
    return Ok(Cue{row:row,at:point});
}
fn compile(events:List<j.Json>)->Result<List<Cue>,String> {
    var rows:Buffer<Cue>=Buffer.empty();
    var issue:String="";
    for event in events {
        if issue=="" {
            let item=cue(event);
            issue=item.fold(fn(c)=>"",fn(e)=>e);
            for x in item.fold(fn(c)=>[c],fn(e)=>[]) {rows=rows.push(x);}
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(rows.freeze());
}
fn track(events:List<j.Json>)->j.Json {
    return j.object([v.str("format",format()),v.whole("version",1),v.entries("events",events)]);
}
pub fn musicalEventTrack(source:j.Json)->Result<j.Json,String> {
    let rows=v.rows(source,"events");
    if !v.only(source,["format","version","events"]) || d.text(source,"format")!=format() ||
        v.value(source,"version")!=1f64 || !v.isArray(d.get(source,"events")) || length(rows)>4096 {return Err(invalid());}
    let checked=compile(rows)?;
    if !v.distinct(checked.map(fn(x)=>v.key(x.row))) {return Err("Duplicate musical cue ID");}
    let order=time.order(checked.map(fn(x)=>x.at));
    let empty=Cue{row:j.null(),at:time.number(0f64)};
    return Ok(track(order.map(fn(i)=>checked.at_or(i,empty).row)));
}
pub fn makeMusicalEvents(events:List<j.Json>)->Result<j.Json,String> {
    return musicalEventTrack(track(events));
}
fn mask(row:j.Json)->u32 {
    if !v.only(row,["name","time","timecode"]) {return 32;}
    return choose(d.has(row,"time"),1,0)+choose(d.has(row,"timecode"),2,0)+choose(d.has(row,"name"),4,0);
}
fn revise(current:j.Json,id:String,fields:j.Json,op:u32)->Result<Cue,String> {
    if op==1 {return cue(d.overlay(j.object([v.str("id",id)]),d.fields(fields)));}
    if op==2 {return cue(d.overlay(v.omit(current,["time","timecode"]),d.fields(fields)));}
    return cue(d.overlay(current,[d.member("name",d.get(fields,"name"))]));
}
fn change(previous:Result<List<j.Json>,String>,edit:j.Json)->Result<List<j.Json>,String> {
    let entries=previous?;
    if !d.object(edit) {return Err("Musical edits need named operation records");}
    let id=v.key(edit);
    let n=length(entries);
    let index=repeat_until(n,n,fn(i)=>i<n,fn(i)=>fn(found)=>if v.key(entries.at_or(i,j.null()))==id {i} else {found});
    let fields=v.omit(edit,["op","id"]);
    let operation=d.text(edit,"op");
    let op=kernel.edit(operation,index<n,mask(fields),true);
    if op==0 {return Err(string_concat("Invalid musical cue edit or ID for ",operation));}
    if op==4 {return Ok(entries.take(index).concat(entries.drop(index+1)));}
    let next=revise(entries.at_or(index,j.null()),id,fields,op)?;
    if op==1 && n==4096 {return Err("Musical edits exceed the event budget");}
    return Ok(entries.take(index).concat([next.row]).concat(entries.drop(index+1)));
}
fn edited(baseline:j.Json,edits:List<j.Json>)->Result<j.Json,String> {
    if length(edits)==0 {return Ok(baseline);}
    let start:Result<List<j.Json>,String>=Ok(v.rows(baseline,"events"));
    let rows=foldl(edits,start,fn(edit)=>fn(prev)=>change(prev,edit))?;
    return makeMusicalEvents(rows);
}
fn payload(row:j.Json)->j.Json {return j.object(v.keep(row,["id","name","detected"]));}
fn address(row:j.Json,exact:Bool)->List<j.Member> {
    let at=if exact && d.has(row,"timecode") {d.get(row,"timecode")} else {d.get(row,"time")};
    return [v.str("id",v.key(row)),d.member("time",at)];
}
fn timeline(events:List<j.Json>,exact:Bool)->j.Json {
    let markers=events.map(fn(x)=>j.object(address(x,exact).concat([v.str("label",d.text(x,"name"))])));
    let cues=events.map(fn(x)=>j.object(address(x,exact).concat([v.str("kind","music-cue"),d.member("detail",payload(x))])));
    return j.object([v.entries("markers",markers),v.entries("events",cues)]);
}
fn pulse(row:j.Json)->j.Json {
    return j.object(v.keep(row,["time","timecode"]).concat([v.str("channel","music:cue"),v.str("kind","pulse"),d.member("value",payload(row))]));
}
pub fn editMusicalEvents(source:j.Json,edits:List<j.Json>,options:j.Json)->Result<Edits,String> {
    let exact=v.field(options,"exact",j.boolean(false));
    if length(edits)>4096 || !v.boolean(exact) {return Err("Expected a bounded musical edit list and a boolean exact-timeline option");}
    let baseline=musicalEventTrack(source)?;
    let value=edited(baseline,edits)?;
    let events=v.rows(value,"events");
    let recording=input.recording(j.object([v.entries("events",events.map(fn(x)=>pulse(x)))]))?;
    return Ok(Edits{value:value,events:events,timeline:timeline(events,exact==j.boolean(true)),recording:recording});
}
pub fn editEvents(source:j.Json,edits:List<j.Json>,options:j.Json)->Result<Edits,String> {
    return editMusicalEvents(source,edits,options);
}
