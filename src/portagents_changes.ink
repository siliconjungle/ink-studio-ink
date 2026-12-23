module StudioModelChanges;
import "portagents_contract.ink" as c;
import "portagents_controlmath.ink" as math;
import "js_math.ink" as m;

pub fn integer(n:f64,lo:f64,hi:f64)->Bool {return c.integer(n,lo,hi);}
pub fn identifier(s:String)->Bool {return c.identifier(s,false);}
pub fn accepted(status:String)->Bool {return status=="ok"||status=="deadline";}
pub fn validValue(value:f64,lo:f64,hi:f64,single:Bool)->Bool {
    return is_finite(value)&&value>=lo&&value<=hi&&(!single||is_finite(f64_from_f32(f32_from_f64(value))));
}
pub fn limit(a:f64,b:f64)->f64 {return m.min(a,b);}
pub fn endAt(a:f64,b:f64)->f64 {return a+b;}
pub fn distance(a:f64,b:f64)->f64 {return a-b;}
pub fn initialBytes(channels:f64,capacity:f64,keys:f64)->f64 {return channels*capacity*8f64+keys;}

record Work {block:f64,rate:f64,limit:f64,}
record Budget {bytes:f64,peakWork:f64,peakRate:f64,peakRemap:f64,valid:Bool,}
pub fn account(current:Budget,bytes:f64,next:Work,previous:Work,overlap:Bool,capacity:f64,channels:f64,transfer:f64)->Budget {
    let single=next.block+next.rate*next.limit;
    let count=m.min(m.min(next.limit,previous.limit),capacity);
    let rate=if overlap {next.rate+previous.rate+channels} else {0f64};
    let blend=if overlap {next.block+previous.block+rate*count} else {0f64};
    return Budget{bytes:current.bytes+bytes,peakWork:m.max(current.peakWork,m.max(single,blend)),
        peakRate:m.max(current.peakRate,m.max(next.rate,rate)),peakRemap:m.max(current.peakRemap,transfer),
        valid:c.integer(blend,0f64,9007199254740991f64)};
}

record Search {lo:u32,hi:u32,}
fn narrow(times:List<f64>,sample:f64,s:Search)->Search {
    let mid=wrapping_shr(s.lo+s.hi,1);
    return if times.at_or(mid,0f64)<=sample {Search{lo:mid+1,hi:s.hi}} else {Search{lo:s.lo,hi:mid}};
}
pub fn upper(times:List<f64>,sample:f64)->u32 {
    return repeat_until(32,Search{lo:0,hi:length(times)},fn(s)=>s.lo>=s.hi,fn(i)=>fn(s)=>narrow(times,sample,s)).lo;
}
fn constant(value:f64)->math.Shape_valueAt_0 {
    return math.Shape_valueAt_0{sample:0f64,end:0f64,from:value,value:value,curve:"linear"};
}
pub fn valueAt(key:math.Shape_valueAt_0,sample:f64)->f64 {return math.valueAt(key,sample);}
// Recompute the start of every interrupted ramp when a key is inserted.
pub fn insert(keys:List<math.Shape_valueAt_0>,initial:f64,key:math.Shape_valueAt_0)->List<math.Shape_valueAt_0> {
    let at=upper(keys.map(fn(k)=>k.sample),key.sample);
    var result:Buffer<math.Shape_valueAt_0>=Buffer.empty();
    var previous:math.Shape_valueAt_0=constant(initial);
    var i:u32=0;
    for unused in buffer_fill(length(keys)+1,0).freeze() {
        let source=if i==at {key} else {keys.at_or(if i<at {i} else {i-1},key)};
        let start=math.valueAt(previous,source.sample);
        previous=math.Shape_valueAt_0{sample:source.sample,end:source.end,from:start,value:source.value,curve:source.curve};
        result=result.push(previous);
        i=i+1;
    }
    return result.freeze();
}
record Swap {sample:f64,end:f64,fade:Bool,}
record Block {index:u32,arriving:Bool,overlap:Bool,stop:f64,}
pub fn block(cursor:f64,end:f64,capacity:f64,active:u32,swaps:List<Swap>)->Block {
    let none=Swap{sample:end,end:end,fade:false};
    let arriving=active<length(swaps)&&swaps.at_or(active,none).sample==cursor;
    let index=if arriving {active+1} else {active};
    let previous=if index>0 {swaps.at_or(index-1,none)} else {none};
    let overlap=previous.fade&&cursor<previous.end;
    let stop=m.min(m.min(end,cursor+capacity),swaps.at_or(index,none).sample);
    return Block{index:index,arriving:arriving,overlap:overlap,stop:if overlap {m.min(stop,previous.end)} else {stop}};
}
record Controls {stop:f64,indices:List<u32>,}
pub fn controls(times:List<List<f64>>,cursor:f64,at:f64,stop:f64,limit:f64)->Controls {
    var indices:Buffer<u32>=Buffer.empty();
    var bound:f64=m.min(stop,cursor+limit);
    for row in times {
        let next=upper(row,cursor-at);
        if next<length(row) {bound=m.min(bound,at+row.at_or(next,0f64));}
        indices=indices.push(next);
    }
    return Controls{stop:bound,indices:indices.freeze()};
}
pub fn samples(key:math.Shape_valueAt_0,cursor:f64,count:u32)->List<f64> {
    return buffer_fill(count,0).freeze().map_indexed(fn(j)=>fn(unused)=>math.valueAt(key,cursor+f64_from_u32(j)));
}
pub fn mix(old:List<f64>,fresh:List<f64>,cursor:f64,sample:f64,end:f64)->List<f64> {
    let fade=math.Shape_blend_0{sample:sample};
    return fresh.map_indexed(fn(j)=>fn(value)=>math.blend(cursor,f64_from_u32(j),fade,end-sample,old.at_or(j,0f64),value));
}
