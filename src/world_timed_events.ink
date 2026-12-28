module Studio.WorldTimedEvents;
import "splats_provenance.ink" as names;
import "std:json" as json;
import "portsocial_core.ink" as timing;
import "portworld_core.ink" as core;

// pu186-world-timed-events. Payload fields are independent of timing so a
// delayed receiver can preserve both the original event and its occurrence.
record Coordinates {sample:Option<f64>,fraction:Option<f64>,}
record Stamp {format:String,time:f64,deliveryTime:Option<f64>,coordinates:Coordinates,}
record Event {data:json.Json,timing:Option<Stamp>,}
record Selection {ready:List<Event>,pending:List<Event>,}
record Port {key:String,events:List<Event>,}
record Boundary {time:f64,ports:List<Port>,}
pub fn format()->String {return "ink-studio/event-time";}
pub fn maxBoundaries()->u32 {return 256;}
pub fn coordinates()->Coordinates {return Coordinates{sample:None,fraction:None};}
pub fn plain(data:json.Json)->Event {return Event{data:data,timing:None};}
fn stamp(time:f64,c:Coordinates)->Stamp {
    return Stamp{format:format(),time:time,deliveryTime:None,coordinates:c};
}
fn valid(s:Stamp)->Bool {
    return core.stamp(s.time,s.deliveryTime.fold(fn(t)=>t,fn(unit)=>s.time),
        s.coordinates.sample.fold(fn(x)=>x,fn(unit)=>0f64),s.coordinates.fraction.fold(fn(x)=>x,fn(unit)=>0f64));
}
pub fn timeOf(event:Event)->Result<Option<f64>,String> {
    if event.timing==None {return Ok(None);}
    let s=event.timing.fold(fn(x)=>x,fn(unit)=>stamp(0f64,coordinates()));
    if s.format!=format() {return Ok(None);}
    if !valid(s) {return Err("Invalid timed event");}
    return Ok(Some(s.time));
}
pub fn delivery(event:Event)->Result<Option<f64>,String> {
    let t=timeOf(event)?;
    if t==None {return Ok(None);}
    return Ok(event.timing.fold(fn(s)=>if s.deliveryTime==None {t} else {s.deliveryTime},fn(unit)=>t));
}
pub fn at(time:f64,event:Event,c:Coordinates)->Result<Event,String> {
    if !timing.timestamp(time) || !json.members(event.data).fold(fn(rows)=>true,fn(e)=>false) {
        return Err("Timed event needs a nonnegative time and a record");
    }
    let data=json.members(event.data).fold(fn(rows)=>rows,fn(e)=>[]);
    let s=stamp(time,c);
    if !valid(s) {return Err("Invalid timed event");}
    return Ok(Event{data:json.object(data.filter(fn(v)=>v.key!="timing")),timing:Some(s)});
}
pub fn withinTime(start:f64,end:f64,fraction:f64)->Result<f64,String> {
    if !timing.fraction(fraction) {return Err("Event fraction must be between zero and one");}
    if fraction==0f64 {return Ok(start);}
    if fraction==1f64 {return Ok(end);}
    return Ok(timing.interpolate(start,end,fraction));
}
pub fn within(start:f64,end:f64,fraction:f64,event:Event,c:Coordinates)->Result<Event,String> {
    let time=withinTime(start,end,fraction)?;
    return at(time,event,c);
}
pub fn select(entries:List<Event>,end:f64,delay:f64)->Result<Selection,String> {
    var ready:Buffer<Event>=Buffer.empty();
    var pending:Buffer<Event>=Buffer.empty();
    var error:String="";
    for event in entries {
        let stampTime=delivery(event);
        let time=stampTime.fold(fn(t)=>t,fn(e)=>None);
        let next=time.fold(fn(t)=>t+delay,fn(unit)=>end);
        error=stampTime.fold(fn(t)=>error,fn(e)=>e);
        if time!=None && !(next<=end || timing.near(next,end)) {
            pending=pending.push(event);
        } else {
            let changed=event.timing.map(fn(s)=>Stamp{..s,deliveryTime:Some(next)});
            ready=ready.push(if time!=None && delay!=0f64 {Event{..event,timing:changed}} else {event});
        }
    }
    if error!="" {return Err(error);}
    return Ok(Selection{ready:ready.freeze(),pending:pending.freeze()});
}

// Order by the complete float key, chaining equal timestamps in input
// order. Only after sorting do four-ULP neighbours share a boundary.
record Row {time:f64,key:String,event:Event,}
fn order(t:f64)->u64 {
    if t==0f64 {return 9223372036854775808;}
    if t<0f64 {return f64_bits(t)^18446744073709551615;}
    return f64_bits(t)|9223372036854775808;
}
fn blank()->Row {return Row{time:0f64,key:"",event:plain(json.object([]))};}
fn ordered(rows:List<Row>)->List<Row> {
    let keys=rows.map(fn(v)=>order(v.time));
    var head:Map<u64,u32>=Map.empty();
    var next:Buffer<u32>=buffer_fill(length(rows),0);
    var i:u32=length(rows);
    for row in rows {
        i=i-1;
        let key=keys.at_or(i,0);
        next=next.set(i,head.get_or(key,0));
        head=head.set(key,i);
    }
    var out:Buffer<Row>=Buffer.empty();
    for key in keys.sort() {
        let j=head.get_or(key,0);
        out=out.push(rows.at_or(j,blank()));
        head=head.set(key,next.at_or(j,0));
    }
    return out.freeze();
}
fn collect(input:List<Port>,start:f64,end:f64)->Result<List<Row>,String> {
    var rows:Buffer<Row>=Buffer.empty();
    var error:String="";
    for port in input {
        for event in port.events {
            let time=delivery(event);
            error=time.fold(fn(t)=>error,fn(e)=>e);
            let t=time.fold(fn(v)=>v.fold(fn(x)=>x,fn(unit)=>start),fn(e)=>start);
            rows=rows.push(Row{key:port.key,event:event,time:timing.clampTime(start,end,t)});
        }
    }
    if error!="" {return Err(error);}
    return Ok(ordered(rows.freeze()));
}
fn grouped(time:f64,rows:List<Row>)->Boundary {
    let ids=names.dictionary(rows.map(fn(v)=>string_concat("/",v.key))).ids;
    let keys=ids.map_indexed(fn(i)=>fn(id)=>wrapping_shl(word_widen_u32_to_u64(id),32)|word_widen_u32_to_u64(i));
    var ports:Buffer<Port>=Buffer.empty();
    var events:Buffer<Event>=Buffer.empty();
    var key:String="";
    var started:Bool=false;
    for word in keys.sort() {
        let row=rows.at_or(word_narrow_u64_to_u32(word&4294967295),blank());
        if started && key!=row.key {
            ports=ports.push(Port{key:key,events:events.freeze()});
            events=Buffer.empty();
        }
        started=true;
        key=row.key;
        events=events.push(row.event);
    }
    if started {ports=ports.push(Port{key:key,events:events.freeze()});}
    return Boundary{time:time,ports:ports.freeze()};
}
// Pass the selected input ports in the receiver's key order.
pub fn boundaries(input:List<Port>,start:f64,end:f64)->Result<List<Boundary>,String> {
    let rows=collect(input,start,end)?;
    var groups:Buffer<Boundary>=Buffer.empty();
    var current:Buffer<Row>=Buffer.empty();
    var count:u32=0;
    var first:f64=0f64;
    for row in rows {
        if count==0 || !timing.near(first,row.time) {
            if count>0 && count<=maxBoundaries() {groups=groups.push(grouped(first,current.freeze()));}
            current=Buffer.empty();
            count=count+1;
            first=row.time;
        }
        current=current.push(row);
    }
    if count>maxBoundaries() {return Err("Timed event boundary budget exceeded");}
    if count>0 {groups=groups.push(grouped(first,current.freeze()));}
    return Ok(groups.freeze());
}
