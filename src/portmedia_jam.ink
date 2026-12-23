module StudioMediaJam;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "portmedia_core.ink" as core;

pub fn valid_ratio(x:f64,y:f64)->Bool {return core.valid_ratio(x,y);}
record Parent {speed:f64,rack:u32,bypass:Bool,}
record Override {speed:f64,rack:u32,bypass:u32,macros:Bool,}
record Branch {speed:f64,rack:u32,bypass:Bool,reuse:Bool,invalid:Bool,}
// Rack 0 removes a chain, rack 1 inherits it. Bypass 0 inherits, 1 is off.
pub fn inherit(parent:Parent,row:Override)->Branch {
    let rack=if row.rack==1 {parent.rack} else {row.rack};
    let reuse=rack==parent.rack && rack!=0;
    let bypass=if row.bypass==0 {reuse && parent.bypass} else {row.bypass==2};
    return Branch{speed:if row.speed==0f64 {parent.speed} else {row.speed},rack:rack,bypass:bypass,reuse:reuse,
        invalid:rack==0 && (row.macros || row.bypass!=0)};
}
record Axis {key:u32,values:List<f64>,}
record Knob {key:u32,value:f64,}
record Setting {index:u32,speed:f64,knobs:List<Knob>,}
pub fn sweep(axes:List<Axis>,count:u32)->List<Setting> {
    var product:u32=1;
    for axis in axes {product=product*length(axis.values);}
    if product>32 || count+product>64 {return [];}
    var results:Buffer<Setting>=Buffer.empty();
    for i in core.indices(product) {
        var index:u32=i;
        var stride:u32=product;
        var speed:f64=0f64;
        var knobs:Buffer<Knob>=Buffer.empty();
        for axis in axes {
            stride=core.idx(floor(f64_from_u32(stride)/f64_from_u32(length(axis.values))));
            let k=core.idx(floor(f64_from_u32(index)/f64_from_u32(stride)));
            index=index-k*stride;
            let x=axis.values.at_or(k,0f64);
            if axis.key==0 {speed=x;} else {knobs=knobs.push(Knob{key:axis.key,value:x});}
        }
        results=results.push(Setting{index:i+1,speed:speed,knobs:knobs.freeze()});
    }
    return results.freeze();
}
pub fn permitted(seconds:f64)->Bool {return seconds<=90f64;}
pub fn valid_duration(frames:f64,rate:f64)->Bool {return frames<=rate*90f64;}
pub fn valid_audition(first:f64,end:f64,rate:f64,frames:f64,count:f64)->Bool {
    let seconds=(end-first)/rate;
    return seconds<=15f64 && seconds*count<=90f64 && frames*count<=12000000f64;
}
pub fn crop(first:f64,end:f64,channels:f64)->List<f64> {return [first*channels,end*channels];}
record Tuning {values:List<f64>,issue:u32,}
pub fn transpose(speed:f64,tunes:List<f64>)->Tuning {
    let cents=1200f64*m.log2(speed);
    let values=tunes.map(fn(x)=>x+cents);
    var i:u32=0;
    var issue:u32=0;
    for x in values {
        i=i+1;
        if issue==0 && (x< -4800f64 || x>4800f64) {issue=i;}
    }
    return Tuning{values:values,issue:issue};
}
pub fn wet(has_rack:Bool,bypass:Bool)->Bool {return has_rack && !bypass;}
pub fn rack_hash(units:List<f64>)->f64 {
    var state:f64=2166136261f64;
    for x in units {state=m.imul(n.bit_xor(state,x),16777619f64);}
    return n.unsigned_right(state,0f64);
}
record Range {low:f64,high:f64,}
pub fn automate(values:List<f64>,targets:List<Range>)->List<List<f64>> {
    return targets.map(fn(t)=>values.map(fn(x)=>t.low+(t.high-t.low)*x));
}
pub fn controls(count:u32,overrides:List<u32>)->List<u32> {
    var slots:Buffer<u32>=buffer_fill(count,0);
    var i:u32=1;
    for key in overrides {
        if key<count {slots=slots.set(key,i);}
        i=i+1;
    }
    return slots.freeze();
}
