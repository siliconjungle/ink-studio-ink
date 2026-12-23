module StudioPortfieldScheduler;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
record Request {id:u32,priority:f64,}
fn blank()->Request {return Request{id:0,priority:0f64};}
fn precedes(a:Request,b:Request)->Bool {return a.priority>b.priority || (a.priority==b.priority && a.id<b.id);}
fn merge(xs:List<Request>,step:u32)->List<Request> {
    var rows:Buffer<Request>=Buffer.empty();
    var left:u32=0;
    var right:u32=step;
    var middle:u32=step;
    for i in g.indices(length(xs)) {
        if i==middle+step {left=i;middle=i+step;right=middle;}
        let a=xs.at_or(left,blank());
        let b=xs.at_or(right,blank());
        if left<middle && (right>=length(xs) || right>=middle+step || precedes(a,b)) {
            rows=rows.push(a);
            left=left+1;
        } else {
            rows=rows.push(b);
            right=right+1;
        }
    }
    return rows.freeze();
}
record Sort {rows:List<Request>,step:u32,}
fn order(xs:List<Request>)->List<Request> {
    let sorted=repeat_until(32,Sort{rows:xs,step:1},fn(v)=>v.step>=length(xs),fn(i)=>fn(v)=>Sort{rows:merge(v.rows,v.step),step:v.step*2});
    return sorted.rows;
}
pub fn requests(rows:List<Request>,count:u32,base:f64,ranked:Bool)->List<Request> {
    var seen:Buffer<Bool>=buffer_fill(count,false);
    var best:Buffer<f64>=buffer_fill(count,0f64);
    var keys:Buffer<u32>=Buffer.empty();
    for r in rows {
        let p=r.priority+base;
        if !seen.at_or(r.id,false) {
            seen=seen.set(r.id,true);
            best=best.set(r.id,p);
            keys=keys.push(r.id);
        } else {
            let prior=best.at_or(r.id,p);
            best=best.set(r.id,m.max(prior,p));
        }
    }
    let ps=best.freeze();
    let unique=keys.freeze().map(fn(k)=>Request{id:k,priority:ps.at_or(k,0f64)});
    return if ranked {order(unique)} else {unique};
}
record Info {revision:u32,bytes:f64,}
record Slot {descriptor:Info,resident:Info,used:f64,failed:Info,}
record Decision {selected:Bool,forget:Bool,}
pub fn matching(a:Info,b:Info)->Bool {return a.bytes>0f64 && a.revision==b.revision && a.bytes==b.bytes;}
pub fn plan(rows:List<Slot>,budget:f64,refresh:Bool)->List<Decision> {
    var out:Buffer<Decision>=Buffer.empty();
    var space:f64=budget;
    for row in rows {
        let d=row.descriptor;
        let forget=refresh || !matching(d,row.failed);
        let cost=if matching(d,row.resident) {row.used} else {d.bytes};
        let select=d.bytes>0f64 && forget && cost<=space;
        if select {space=space-cost;}
        out=out.push(Decision{selected:select,forget:forget});
    }
    return out.freeze();
}
record Ledger {used:f64,reserved:f64,sequence:f64,starts:f64,}
pub fn transition(q:Ledger,event:String,size:f64)->Ledger {
    if event=="evict" {return Ledger{..q,used:q.used-size,sequence:q.sequence+1f64};}
    if event=="reserve" {return Ledger{..q,reserved:q.reserved+size,starts:q.starts-1f64};}
    if event=="settle" {return Ledger{..q,reserved:q.reserved-size};}
    if event=="frame" {return Ledger{..q,starts:size};}
    return Ledger{..q,used:q.used+size,sequence:q.sequence+1f64};
}
pub fn capacity(q:Ledger,budget:f64,loading:f64,concurrency:f64,bytes:f64)->Bool {
    return loading<concurrency && q.starts!=0f64 && bytes<=budget-q.used-q.reserved;
}
record Status {known:Bool,error:Bool,available:Bool,failed:Bool,admitted:Bool,ready:Bool,loading:Bool,}
pub fn state(s:Status)->String {
    if !s.known {return "missing";}
    if s.error {return "failed";}
    if !s.available {return "unavailable";}
    if s.failed {return "failed";}
    if !s.admitted {return "budget";}
    if s.ready {return "ready";}
    return if s.loading {"loading"} else {"queued"};
}
pub fn waiter(states:List<String>)->u32 {
    var first:u32=length(states);
    var pending:Bool=false;
    for i in g.indices(length(states)) {
        let state=states.at_or(i,"");
        if state!="ready" {pending=true;}
        if first==length(states) && (state=="failed" || state=="unavailable" || state=="budget") {first=i;}
    }
    return if first==length(states) && pending {first+1} else {first};
}
