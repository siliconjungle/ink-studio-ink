module Studio.RenderEffectBirths;
import "splats_fields.ink" as fields;
import "js_number.ink" as js;
import "std:binary64_decimal" as decimal;

// KIT.splatEffects.births in src/kit/pam-splat-effects.js. Keep a lazy
// window of serials. Asking for a late frame costs only the live interval.
// Only the seed is a JS bitwise integer. The serial in the label can
// exceed 2^32 even within the permitted emitter time and rate ranges.
record Clock {start:f64,end:f64,rate:f64,low:f64,high:f64,seed:f64,}
record Schedule {clock:Clock,time:f64,first:f64,last:f64,}
record Dice {seed:u32,index:u32,}
record Draw {value:f64,next:Dice,}
record Birth {serial:f64,birth:f64,age:f64,phase:f64,random:Dice,}
record Page {live:List<Birth>,next:f64,more:Bool,}

pub fn defaults()->Clock {
    return Clock{start:0f64,end:f64_from_bits(9218868437227405312),rate:36f64,low:0.25f64,high:0.55f64,seed:1f64};
}
pub fn draw(random:Dice)->Draw {
    return Draw{value:fields.draw(random.seed,random.index),next:Dice{..random,index:random.index+1}};
}
pub fn births(clock:Clock,time:f64)->Schedule {
    let stop=if time<clock.end {time} else {clock.end};
    let w=fields.window(clock.start,stop,clock.rate,clock.high,time);
    return Schedule{clock:clock,time:time,first:w.first,last:w.last};
}
fn stream(seed:f64,serial:f64)->u32 {
    let label=decimal.finite(serial).fold(fn(s)=>s,fn(unit)=>"0");
    return fields.emitterSeed(js.uint32(seed),string_concat("splat-emitter:",label));
}
pub fn at(s:Schedule,serial:f64)->Option<Birth> {
    if serial<s.first || serial>s.last || !is_finite(serial) || floor(serial)!=serial {return None;}
    let q=s.clock;
    let seed=stream(q.seed,serial);
    let p=fields.particle(q.start,q.rate,serial,s.time,q.low,q.high,fields.draw(seed,0));
    if !p.active {return None;}
    return Some(Birth{serial:serial,birth:p.birth,age:p.age,phase:p.phase,random:Dice{seed:seed,index:1}});
}
// Call next page at result.next while result.more. A validated emitter
// always fits one page. A caller using births alone can request more.
pub fn page(s:Schedule,first:f64)->Page {
    var serial:f64=if first<s.first {s.first} else {ceil(first)};
    var live:Buffer<Birth>=Buffer.empty();
    var i:u32=0;
    while i<4096 && serial<=s.last && serial<=9007199254740991f64 limit 4096 {
        live=match at(s,serial) {Some(p)=>live.push(p),None=>live,};
        serial=serial+1f64;
        i=i+1;
    }
    return Page{live:live.freeze(),next:serial,more:serial<=s.last && serial<=9007199254740991f64};
}
