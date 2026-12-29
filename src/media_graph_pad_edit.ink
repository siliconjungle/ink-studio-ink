module Studio.MediaGraphPadEdit;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portmedia_rhythm.ink" as rhythm;
import "media_graph_input.ink" as input;
import "media_graph_records.ink" as v;
import "media_graph_pads.ink" as pads;

fn routeFields()->List<String> {return ["duration"].concat(pads.triggerFields());}
fn validRoute(entry:j.Member)->Bool {
    return v.id(entry.key) && v.only(entry.value,routeFields()) && pads.trigger(entry.value).fold(fn(x)=>true,fn(e)=>false);
}
fn pulse(row:input.Event,routes:j.Json)->rhythm.Pulse {
    return rhythm.Pulse{pulse:row.pulse,route:choose(d.has(routes,row.channel),1,0),enabled:d.get(row.row,"value")!=j.boolean(false)};
}
fn controls(value:j.Json)->j.Json {
    if value==j.boolean(true) {return j.object([]);}
    if is_finite(d.number(value)) {return j.object([d.member("velocity",value)]);}
    return value;
}
// A supplied route and per-pulse play settings are overlaid by field.
// Scalar and empty array spreads have no keys. Nonempty strings and arrays
// would add numeric property names, which are invalid per-hit controls.
fn mergePlay(route:j.Json,control:j.Json)->Result<j.Json,String> {
    let left=d.get(route,"play");
    let right=d.get(control,"play");
    if v.string(right)!="" || length(v.items(right))>0 {return Err("Invalid per-hit controls");}
    let combined=d.overlay(route,d.fields(control));
    if d.object(left) || d.object(right) || v.isArray(right) || right==j.boolean(true) ||
        (is_finite(d.number(right)) && d.number(right)!=0f64) {
        return Ok(d.overlay(combined,[d.member("play",d.overlay(left,d.fields(right)))]));
    }
    return Ok(combined);
}
fn captured(row:input.Event,i:u32,route:j.Json)->Result<j.Json,String> {
    let control=controls(d.get(row.row,"value"));
    if !v.only(control,routeFields()) || d.has(control,"pad") {
        return Err("A pad pulse needs velocity, true or a record of hit controls");
    }
    let fields=mergePlay(route,control)?;
    let at=v.field(row.row,"timecode",d.get(row.row,"time"));
    let uid=string_concat("pulse-",v.token(f64_from_u32(i)));
    return Ok(j.object([v.str("id",uid)].concat(d.fields(fields)).concat([d.member("time",at)])));
}
pub fn capture(recording:j.Json,routes:j.Json,options:j.Json)->Result<j.Json,String> {
    if !d.object(routes) || length(d.fields(routes))>64 ||
        !foldl(d.fields(routes),true,fn(entry)=>fn(ok)=>ok && validRoute(entry)) {
        return Err("Pad capture needs named input channel routes");
    }
    let source=input.prepare(recording)?;
    let selected=rhythm.capture(source.events.map(fn(row)=>pulse(row,routes)));
    var rows:Buffer<j.Json>=Buffer.empty();
    var error:String="";
    for i in selected {
        if error=="" {
            let row=source.events.at_or(i,input.blank());
            let result=captured(row,i,d.get(routes,row.channel));
            error=result.fold(fn(x)=>"",fn(e)=>e);
            rows=rows.push(result.fold(fn(x)=>x,fn(e)=>j.null()));
        }
    }
    if error!="" {return Err(error);}
    return pads.checked(rows.freeze(),options);
}
pub fn capturePadPerformance(source:j.Json,routes:j.Json,options:j.Json)->Result<pads.Output,String> {
    let value=capture(source,routes,options)?;
    return Ok(pads.output(value));
}
fn name(op:j.Json)->String {return if d.text(op,"op")=="add" {v.key(d.get(op,"event"))} else {v.key(op)};}
fn plan(op:j.Json,key:u32)->rhythm.Edit {
    let kind=d.text(op,"op");
    if kind=="add" {
        return rhythm.Edit{id:key,action:1,valid:v.only(op,["op","event"]) && v.id(name(op))};
    }
    if kind=="delete" {return rhythm.Edit{id:key,action:2,valid:v.id(name(op)) && v.only(op,["op","id"])};}
    let changes=d.get(op,"changes");
    let valid=kind=="set" && v.id(name(op)) && v.only(op,["op","id","changes"]) &&
        v.only(changes,pads.eventFields()) && !d.has(changes,"id");
    let play=d.get(changes,"play");
    return rhythm.Edit{id:key,action:choose(play!=j.null() && !d.object(play),4,3),valid:valid};
}
fn cleared(raw:j.Json)->j.Json {return j.object(d.fields(raw).filter(fn(f)=>f.value!=j.null()));}
fn change(before:j.Json,fields:j.Json)->j.Json {
    let play=d.get(fields,"play");
    let row=d.overlay(before,d.fields(fields));
    let keep=d.fields(row).filter(fn(f)=>!d.has(fields,f.key) || f.value!=j.null());
    if play==j.null() {return j.object(keep);}
    let updated=cleared(d.overlay(d.get(before,"play"),d.fields(play)));
    return d.overlay(j.object(keep),[d.member("play",updated)]);
}
fn apply(rows:List<j.Json>,ops:List<j.Json>)->Result<List<j.Json>,String> {
    let keys=v.slots(rows.map(fn(row)=>v.key(row)).concat(ops.map(fn(op)=>name(op))));
    let edits=ops.map_indexed(fn(i)=>fn(op)=>plan(op,keys.at_or(length(rows)+i,0)));
    let schedule=rhythm.edit(keys.take(length(rows)),edits,length(keys)+1);
    if schedule.issue==1 {return Err("Invalid pad event to add");}
    if schedule.issue==2 {return Err("Unknown pad event to edit");}
    if schedule.issue==3 {return Err("Invalid pad edit");}
    if schedule.issue==4 {return Err("Per-hit changes need a record");}
    var values:Buffer<j.Json>=buffer_fill(length(keys)+1,j.null());
    var i:u32=0;
    for row in rows {values=values.set(keys.at_or(i,0),row);i=i+1;}
    for write in schedule.writes {
        let op=ops.at_or(write.op,j.null());
        let row=if write.replace {d.get(op,"event")} else {change(values.at_or(write.key,j.null()),d.get(op,"changes"))};
        values=values.set(write.key,row);
    }
    let result=values.freeze();
    return Ok(schedule.rows.map(fn(key)=>result.at_or(key,j.null())));
}
pub fn edit(source:j.Json,edits:List<j.Json>)->Result<j.Json,String> {
    let original=pads.validate(source)?;
    if length(edits)>8192 {return Err("Invalid pad edit list");}
    // Validate the entire new performance once. A later operation may repair
    // an intermediate gate or remove a newly added event in the same edit.
    let rows=apply(v.rows(original,"events"),edits)?;
    return pads.checked(rows,d.get(original,"options"));
}
pub fn editPadPerformance(source:j.Json,edits:List<j.Json>)->Result<pads.Output,String> {
    let value=edit(source,edits)?;
    return Ok(pads.output(value));
}
