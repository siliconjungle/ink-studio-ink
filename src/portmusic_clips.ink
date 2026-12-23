module StudioMusicClips;
import "js_math.ink" as math;

fn epsilon()->f64 {return 1e-8f64;}
record Window {from:f64,to:f64,}
record Slice {time:f64,end:f64,split:Bool,unchanged:Bool,}
record Mask {slices:Buffer<Slice>,time:f64,done:Bool,}
fn remove(s:Mask,w:Window,end:f64)->Mask {
    if w.to<=s.time+epsilon() {return s;}
    if w.from>=end-epsilon() {return Mask{slices:s.slices,time:s.time,done:true};}
    let out=if w.from>s.time+epsilon() {
        s.slices.push(Slice{time:s.time,end:w.from,split:true,unchanged:false})
    } else {s.slices};
    return Mask{slices:out,time:math.max(s.time,w.to),done:false};
}
pub fn retain(start:f64,end:f64,windows:List<Window>)->List<Slice> {
    let initial=Mask{slices:Buffer.empty(),time:start,done:false};
    let s=repeat_until(length(windows),initial,fn(old)=>old.done,
        fn(i)=>fn(old)=>remove(old,windows.at_or(i,Window{from:0f64,to:0f64}),end));
    if s.time<end-epsilon() {
        return s.slices.push(Slice{time:s.time,end:end,split:false,unchanged:s.time==start}).freeze();
    }
    return s.slices.freeze();
}
fn audible(t:f64,attacks:List<Window>)->Bool {
    var keep:Bool=true;
    for w in attacks {
        if t>=w.from-epsilon() && t<w.to-epsilon() {keep=false;}
    }
    return keep;
}
// Stable two-pass sort by binary64 time. Normalize signed zero before
// ordering, then append each pass's original ordinal as a tie breaker.
fn bits(t:f64)->u64 {
    if t==0f64 {return 9223372036854775808;}
    return if t<0f64 {f64_bits(t)^18446744073709551615} else {f64_bits(t)^9223372036854775808};
}
fn key(t:f64,high:Bool,i:u32)->u64 {
    let word=if high {wrapping_shr(bits(t),32)} else {bits(t) & 4294967295};
    return wrapping_shl(word,32) | word_widen_u32_to_u64(i);
}
fn ordered(times:List<f64>,ids:List<u32>,high:Bool)->List<u32> {
    let keys=ids.map_indexed(fn(i)=>fn(id)=>key(times.at_or(id,0f64),high,i));
    return keys.sort().map(fn(k)=>ids.at_or(word_narrow_u64_to_u32(k),0));
}
pub fn order(times:List<f64>,attacks:List<Window>,extra:u32)->List<u32> {
    let ids=times.map_indexed(fn(i)=>fn(t)=>i).filter(fn(i)=>i>=extra || audible(times.at_or(i,0f64),attacks));
    return ordered(times,ordered(times,ids,false),true);
}
record Span {beat:f64,size:f64,mode:u32,}
pub fn within(span:Span,end:f64,prior:f64)->Bool {
    return span.beat+span.size<=end+epsilon() && span.beat>=prior-epsilon();
}
pub fn end_beat(beat:f64,size:f64)->f64 {return beat+size;}
pub fn next_loop(i:u32,period:f64,size:f64)->Bool {return f64_from_u32(i)*period<size-epsilon();}
pub fn offset(i:u32,period:f64,beat:f64)->f64 {return f64_from_u32(i)*period+beat;}
record Address {play:Bool,beat:f64,stop:f64,}
pub fn address(start:f64,size:f64,at:f64,duration:f64)->Address {
    return Address{play:at<size-epsilon(),beat:start+at,stop:start+at+duration};
}
pub fn crop(looped:Bool,stop:f64,end:f64)->Bool {return looped && stop>end+epsilon();}
pub fn adjacent(end:f64,time:f64,midi:f64,pitch:f64,velocity:f64)->Bool {
    return math.abs(end-time)<epsilon() && midi==pitch && velocity>0f64;
}
pub fn valid_clip(beat:f64,size:f64,period:f64,voices:u32)->Bool {
    return beat>=0f64 && beat<=65536f64 && size>=0.0625f64 && size<=256f64 &&
        period>=0.0625f64 && period<=256f64 && voices>=1 && voices<=8;
}
pub fn find(names:List<String>,key:String)->u32 {
    let zero:u32=0;
    return repeat_until(length(names),zero,fn(i)=>names.at_or(i,"")==key,fn(k)=>fn(i)=>i+1);
}
