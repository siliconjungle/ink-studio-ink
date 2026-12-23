module StudioMediaBallot;
import "portmedia_core.ink" as core;
import "js_number.ink" as n;
import "js_math.ink" as m;
pub fn valid_audio(rate:f64,channels:f64,length:f64)->Bool {return core.valid_audio(rate,channels,length);}
pub fn normalized(samples:List<f64>)->Bool {return core.normalized(samples);}
pub fn excerpt(samples:List<f64>)->List<f64> {
    return samples.map(fn(x)=>if x==0f64 {0f64} else {m.min(8388607f64,n.round(x*8388608f64))+0f64});
}
pub fn checksum(data:List<f64>,seed:f64)->f64 {
    var value:f64=seed;
    for x in data {value=m.imul(n.bit_xor(value,x),16777619f64);}
    return n.unsigned_right(value,0f64);
}
pub fn signature(data:List<f64>)->List<f64> {
    return [checksum(data,2166136261f64),checksum(data,2654435769f64)];
}
pub fn labels(size:u32,flexible:Bool)->List<String> {
    let keys=["a","b","c","d"];
    return if flexible && size<4 {core.indices(size).map(fn(i)=>keys.at_or(i,""))} else {keys};
}
record Choice {labels:List<String>,tie:Bool,}
pub fn choice(all:List<String>,picked:List<String>)->Choice {
    var out:Buffer<String>=Buffer.empty();
    for key in all {
        for label in picked {
            if key==label {out=out.push(label);}
        }
    }
    return Choice{labels:out.freeze(),tie:length(picked)>1};
}
record RecordVote {listener:u32,rate:u32,excerpts:List<u32>,votes:List<u32>,}
record Pair {left:u32,right:u32,rate:u32,}
fn occurrences(values:List<u32>,key:u32)->u32 {
    var hits:u32=0;
    for x in values {if x==key {hits=hits+1;}}
    return hits;
}
fn opinion(p:Pair,row:RecordVote)->u32 {
    if row.rate!=p.rate || p.left==p.right {return 0;}
    if occurrences(row.excerpts,p.left)!=1 || occurrences(row.excerpts,p.right)!=1 {return 0;}
    let a=occurrences(row.votes,p.left)>0;
    let b=occurrences(row.votes,p.right)>0;
    return if a && b {3} else {if a {1} else {if b {2} else {0}}};
}
pub fn votes(p:Pair,rows:List<RecordVote>,listeners:u32)->List<String> {
    var order:Buffer<u32>=Buffer.empty();
    var state:Buffer<u32>=buffer_fill(listeners,0);
    for row in rows {
        let next=opinion(p,row);
        if next>0 {
            let prior=state.at_or(row.listener,0);
            if prior==0 {order=order.push(row.listener);}
            state=state.set(row.listener,if prior==0 || prior==next {next} else {4});
        }
    }
    let values=state.freeze();
    var result:Buffer<String>=Buffer.empty();
    for key in order.freeze() {
        let value=values.at_or(key,0);
        if value!=4 {result=result.push(if value==1 {"left"} else {if value==2 {"right"} else {"tie"}});}
    }
    return result.freeze();
}
pub fn candidate(rows:List<String>,key:String)->u32 {
    var index:u32=0;
    var found:u32=0;
    for row in rows {
        index=index+1;
        if found==0 && row==key {found=index;}
    }
    return found;
}
pub fn tags(question:String,series:String)->List<String> {return if question==series {[question]} else {[question,series]};}
