module StudioIncidentLifecycle;
import "portagents_contract.ink" as c;
import "js_number.ink" as n;
import "js_math.ink" as m;

pub fn validCount(value:f64,max:f64)->Bool {return c.integer(value,0f64,max);}
pub fn live(status:String)->Bool {return status=="available"||status=="active"||status=="suspended";}
record Demand {slot:u32,units:f64,}
pub fn usage(size:u32,holds:List<Demand>)->List<f64> {
    var totals:Buffer<f64>=buffer_fill(size,0f64);
    for row in holds {
        let value=totals.at_or(row.slot,0f64)+row.units;
        totals=totals.set(row.slot,value);
    }
    return totals.freeze();
}
record Pressure {used:f64,limit:f64,requested:f64,}
record Summary {used:f64,limit:f64,remaining:f64,requested:f64,limited:Bool,}
record Report {rows:List<Summary>,blocked:List<u32>,ready:Bool,within:Bool,}
pub fn report(rows:List<Pressure>)->Report {
    var summaries:Buffer<Summary>=Buffer.empty();
    var blockers:Buffer<u32>=Buffer.empty();
    var ready:Bool=true;
    var within:Bool=true;
    var index:u32=0;
    for row in rows {
        let limited=row.limit>=0f64;
        let remaining=if limited {row.limit-row.used} else {0f64};
        if limited&&row.requested>remaining {ready=false;blockers=blockers.push(index);}
        within=within&&(!limited||remaining>=0f64);
        summaries=summaries.push(Summary{used:row.used,limit:row.limit,remaining:remaining,requested:row.requested,limited:limited});
        index=index+1;
    }
    return Report{rows:summaries.freeze(),blocked:blockers.freeze(),ready:ready,within:within};
}
fn ticks(seconds:f64,dt:f64,up:Bool)->f64 {
    let steps=seconds/dt;
    let nearest=n.round(steps);
    if m.abs(steps-nearest)<=8.881784197001252e-16f64*m.max(1f64,steps) {return nearest;}
    return if up {0f64-floor(0f64-steps)} else {floor(steps)};
}
record Window {opensAt:f64,closesBefore:f64,valid:Bool,}
pub fn window(start:f64,end:f64,dt:f64,maximum:f64)->Window {
    let first=ticks(start,dt,true);
    let last=ticks(end,dt,false);
    return Window{opensAt:m.max(1f64,first),closesBefore:last+1f64,valid:validCount(first,maximum)&&validCount(last,maximum)};
}
pub fn beforeDeadline(opens:f64,deadline:f64)->Bool {return opens<deadline;}
record Gate {tick:f64,ready:Bool,reason:String,}
pub fn gate(tick:f64,opens:f64,closes:f64,condition:Bool,matched:Bool)->Gate {
    if tick<opens {return Gate{tick:tick,ready:false,reason:"before-anchor-window"};}
    if tick>=closes {return Gate{tick:tick,ready:false,reason:"anchor-window-missed"};}
    if !condition {return Gate{tick:tick,ready:true,reason:"anchor-window-open"};}
    let reason=if matched {"anchor-condition-matched"} else {"anchor-condition-unmet"};
    return Gate{tick:tick,ready:matched,reason:reason};
}
record Candidate {opens:f64,conditional:Bool,queued:Bool,terminal:Bool,expires:f64,scheduled:Bool,}
pub fn reservation(rows:List<Candidate>,tick:f64,beat:f64)->u32 {
    var earliest:f64=beat;
    var index:u32=0;
    var winner:u32=length(rows);
    for row in rows {
        let pending=if row.queued {!row.terminal&&row.expires>row.opens} else {row.scheduled};
        if !row.conditional&&pending&&row.opens>tick&&row.opens<earliest {
            winner=index;
            earliest=row.opens;
        }
        index=index+1;
    }
    return winner;
}
pub fn placement(status:String,queued:Bool,tick:f64,close:f64,deadline:f64)->String {
    if status=="dispatched" {return "placed";}
    if status=="expired"||tick>=m.min(close,deadline) {return "missed";}
    return if queued {"queued"} else {"waiting"};
}
pub fn blockers(gateBlocked:Bool,reason:String,feasible:Bool,pressure:Bool,cooldown:Bool)->List<String> {
    var result:Buffer<String>=Buffer.empty();
    if gateBlocked {result=result.push(reason);}
    if !feasible {result=result.push("feasibility");}
    if !pressure {result=result.push("pressure");}
    if !cooldown {result=result.push("recovery-cooldown");}
    return result.freeze();
}
pub fn catalogStatus(candidate:Bool,expired:Bool,started:Bool,lifecycle:Bool,triggers:Bool)->String {
    if candidate {return if expired {"expired"} else {"pending"};}
    if started {return if lifecycle {"pending"} else {"started"};}
    return if lifecycle||triggers {"waiting"} else {"registered"};
}
pub fn matches(id:Bool,category:Bool,tags:List<Bool>,bounded:Bool,intensity:f64,min:f64,max:f64)->Bool {
    var valid:Bool=id&&category&&(!bounded||(intensity>=min&&intensity<=max));
    for tag in tags {valid=valid&&tag;}
    return valid;
}
pub fn increment(count:f64)->f64 {return count+1f64;}
pub fn deferred(candidates:List<u32>,preferred:List<u32>,count:u32)->List<u32> {
    var mask:Buffer<Bool>=buffer_fill(count,false);
    for id in preferred {mask=mask.set(id,true);}
    var result:Buffer<u32>=Buffer.empty();
    for id in candidates {
        if !mask.at_or(id,false) {result=result.push(id);}
    }
    return result.freeze();
}
record Queue {ready:List<u32>,blocked:List<u32>,closed:List<u32>,}
pub fn partition(statuses:List<String>)->Queue {
    var ready:Buffer<u32>=Buffer.empty();
    var blocked:Buffer<u32>=Buffer.empty();
    var closed:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for status in statuses {
        if status=="ready" {ready=ready.push(i);}
        else {if status=="blocked" {blocked=blocked.push(i);} else {closed=closed.push(i);}}
        i=i+1;
    }
    return Queue{ready:ready.freeze(),blocked:blocked.freeze(),closed:closed.freeze()};
}
