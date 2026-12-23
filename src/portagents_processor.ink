module StudioWorldProcessor;
import "portagents_contract.ink" as c;
import "js_number.ink" as n;
import "js_math.ink" as m;

pub fn identifier(name:String)->Bool {return c.identifier(name,false);}
pub fn integer(value:f64,lo:f64,hi:f64)->Bool {return c.integer(value,lo,hi);}
pub fn limits(samples:f64,work:f64,bytes:f64,maxBlock:f64,deadline:f64)->Bool {
    return c.integer(samples,1f64,maxBlock)&&c.integer(work,1f64,9007199254740991f64)&&
        c.integer(bytes,0f64,67108864f64)&&deadline>0f64&&deadline<=60000f64;
}
record Layout {stride:f64,count:f64,}
pub fn stateBytes(rows:List<Layout>)->f64 {
    var total:f64=0f64;
    for row in rows {total=total+row.stride*row.count;}
    return total;
}
pub fn size(count:f64,stride:f64)->f64 {return count*stride;}
pub fn encodedSize(bytes:f64)->f64 {return floor((bytes+2f64)/3f64)*4f64;}
pub fn budget(total:f64,bytes:f64)->f64 {return total+bytes;}
pub fn fits(total:f64)->Bool {return total<=8388608f64;}
record Allocation {bytes:f64,charge:f64,retained:Bool,rollback:Bool,within:Bool,portable:Bool,}
pub fn allocation(count:f64,stride:f64,role:String,allocated:f64,maxBytes:f64,stored:f64,maxState:f64,states:f64)->Allocation {
    let bytes=count*stride;
    let retained=role=="state";
    let rollback=retained||role=="output";
    let charge=if rollback {bytes*2f64} else {bytes};
    return Allocation{bytes:bytes,charge:charge,retained:retained,rollback:rollback,
        within:allocated+charge<=maxBytes,portable:!retained||(stored+bytes<=maxState&&states<64f64)};
}
pub fn effective(samples:f64,work:f64,block:f64,rate:f64)->f64 {
    if rate==0f64 {return samples;}
    return m.min(samples,floor((work-block)/rate));
}
pub fn hashInstance(units:List<u32>,seed:f64)->u32 {
    var h:u32=n.uint32(seed);
    for code in units {h=(h^code)*16777619;}
    return h;
}
pub fn randomAt(sample:f64,stream:f64,seed:u32)->f64 {
    let high=n.uint32(floor(sample/4294967296f64));
    let key=n.uint32(sample)^(high*2246822507)^seed^(n.uint32(stream)*2654435761);
    let a=(key^wrapping_shr(key,16))*2146121005;
    let b=(a^wrapping_shr(a,15))*2221713035;
    return f64_from_u32(b^wrapping_shr(b,16))/4294967296f64;
}
record Charge {refused:Bool,work:f64,}
pub fn charge(previous:Charge,units:f64,limit:f64)->Charge {
    let refused=previous.refused||units>limit-previous.work;
    return Charge{refused:refused,work:if refused {previous.work} else {previous.work+units}};
}
record Request {end:f64,work:f64,valid:Bool,representable:Bool,status:String,}
pub fn request(position:f64,count:f64,block:f64,rate:f64,maximum:f64,limit:f64)->Request {
    let end=position+count;
    let work=if count==0f64 {0f64} else {block+rate*count};
    let status=if count>maximum {"sample-capacity"} else {if count>limit {"work-capacity"} else {if count==0f64 {"empty"} else {"run"}}};
    return Request{end:end,work:work,valid:c.integer(count,0f64,9007199254740991f64)&&c.integer(end,-9007199254740991f64,9007199254740991f64),
        representable:c.integer(work,0f64,9007199254740991f64),status:status};
}
record Counters {position:f64,processed:f64,completed:f64,peakSamples:f64,peakWork:f64,}
pub fn progress(stats:Counters,count:f64,work:f64,rollback:Bool)->Counters {
    let amount=if rollback {-count} else {count};
    return Counters{position:stats.position+amount,processed:stats.processed+amount,
        completed:stats.completed+(if rollback {-1f64} else {1f64}),
        peakSamples:if rollback {stats.peakSamples} else {m.max(stats.peakSamples,count)},
        peakWork:if rollback {stats.peakWork} else {m.max(stats.peakWork,work)}};
}
// Reports can be read inside a host hook. Admission records the requested
// work immediately. Failures, commits and the final clock sample are distinct
// transitions, so a failed input check never appears as a processor fault.
record History {requests:f64,sampleOverruns:f64,workOverruns:f64,faults:f64,deadlines:f64,}
record Measurement {peakMs:f64,lastMs:f64,totalMs:f64,timedBlocks:f64,meanMs:f64,}
record State {history:History,measurement:Measurement,requested:f64,lastWork:f64,undo:f64,status:String,}
pub fn start()->State {
    return State{history:History{requests:0f64,sampleOverruns:0f64,workOverruns:0f64,faults:0f64,deadlines:0f64},
        measurement:Measurement{peakMs:-1f64,lastMs:-1f64,totalMs:0f64,timedBlocks:0f64,meanMs:-1f64},
        requested:0f64,lastWork:-1f64,undo:0f64,status:"ready"};
}
fn addIf(count:f64,condition:Bool)->f64 {return if condition {count+1f64} else {count};}
fn update(h:History,status:String,requesting:Bool)->History {
    return History{requests:addIf(h.requests,requesting),
        sampleOverruns:addIf(h.sampleOverruns,status=="sample-capacity"),
        workOverruns:addIf(h.workOverruns,status=="work-capacity"),
        faults:addIf(h.faults,status=="fault"),deadlines:addIf(h.deadlines,status=="deadline")};
}
pub fn admit(s:State,count:f64,plan:Request)->State {
    let prev=s.measurement;
    let measurement=Measurement{peakMs:prev.peakMs,lastMs:-1f64,totalMs:prev.totalMs,
        timedBlocks:prev.timedBlocks,meanMs:prev.meanMs};
    return State{history:update(s.history,plan.status,true),measurement:measurement,
        requested:count,lastWork:if plan.representable {plan.work} else {-1f64},undo:0f64,
        status:if plan.status=="run" {s.status} else {plan.status}};
}
pub fn settle(s:State,charge:Charge,fault:Bool,pair:Bool)->State {
    let status=if fault {"fault"} else {if charge.refused {"work-capacity"} else {"publish"}};
    return State{history:update(s.history,status,false),measurement:s.measurement,requested:s.requested,
        lastWork:if fault {s.lastWork} else {charge.work},
        undo:if pair&&status=="publish" {s.requested} else {0f64},
        status:if status=="publish" {s.status} else {status}};
}
pub fn clearUndo(s:State,rolledBack:Bool)->State {
    return State{history:s.history,measurement:s.measurement,requested:s.requested,lastWork:s.lastWork,undo:0f64,
        status:if rolledBack {"rolled-back"} else {s.status}};
}
fn measure(prev:Measurement,elapsed:f64)->Measurement {
    if !is_finite(elapsed)||elapsed<0f64 {return prev;}
    let count=prev.timedBlocks+1f64;
    let sumMs=prev.totalMs+elapsed;
    return Measurement{peakMs:m.max(m.max(prev.peakMs,0f64),elapsed),lastMs:elapsed,totalMs:sumMs,
        timedBlocks:count,meanMs:sumMs/count};
}
pub fn finish(s:State,startMs:f64,endMs:f64,deadline:f64)->State {
    let measurement=measure(s.measurement,endMs-startMs);
    let status=if measurement.lastMs>=0f64&&measurement.lastMs>deadline {"deadline"} else {"ok"};
    return State{history:update(s.history,status,false),measurement:measurement,requested:s.requested,lastWork:s.lastWork,
        undo:s.undo,status:status};
}
record Deadline {startSample:f64,endSample:f64,elapsedMs:f64,deadlineMs:f64,}
pub fn deadline(position:f64,s:State,threshold:f64)->Deadline {
    return Deadline{startSample:position-s.requested,endSample:position,elapsedMs:s.measurement.lastMs,deadlineMs:threshold};
}
