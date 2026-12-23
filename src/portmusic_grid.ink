module StudioMusicGrid;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Span {from:f64,to:f64,}
pub fn inside(beat:f64,a:f64,b:f64)->Bool {return beat>=a-1e-7f64 && beat<b-1e-7f64;}
pub fn subtract(a:f64,b:f64,blocks:List<Span>)->List<Span> {
    var at:f64=a;
    var out:Buffer<Span>=Buffer.empty();
    for block in blocks {
        if !(block.to<=at || block.from>=b) {
            if block.from>at {out=out.push(Span{from:at,to:block.from});}
            at=math.max(at,block.to);
        }
    }
    if at<b {out=out.push(Span{from:at,to:b});}
    return out.freeze();
}
record Search {lo:u32,hi:u32,}
fn narrow(times:List<f64>,x:f64,s:Search)->Search {
    let mid=wrapping_shr(s.lo+s.hi,1);
    return if times.at_or(mid,0f64)<=x {Search{lo:mid+1,hi:s.hi}} else {Search{lo:s.lo,hi:mid}};
}
fn upper(times:List<f64>,x:f64,first:u32)->u32 {
    return repeat_until(32,Search{lo:first,hi:length(times)},fn(s)=>s.lo>=s.hi,fn(i)=>fn(s)=>narrow(times,x,s)).lo;
}
pub fn phrase(starts:List<f64>,beat:f64)->u32 {return upper(starts,beat+1e-8f64,0);}
pub fn sounding(beat:f64,end:f64)->Bool {return beat<end-1e-8f64;}
pub fn sample(times:List<f64>,values:List<f64>,t:f64)->f64 {
    if t<=times.at_or(0,0f64) {return values.at_or(0,0f64);}
    let hi=upper(times,t,1);
    let a=values.at_or(hi-1,0f64);
    if hi>=length(times) {return a;}
    let at=times.at_or(hi-1,0f64);
    return a+(values.at_or(hi,0f64)-a)*((t-at)/(times.at_or(hi,0f64)-at));
}
pub fn gain(a:f64,b:f64,start:f64,end:f64,frame:f64)->f64 {
    if frame>=end {return b;}
    return a+(b-a)*(frame-start)/(end-start);
}
pub fn multiply(a:f64,b:f64)->f64 {return a*b;}
record Indices {timing:f64,accent:f64,}
pub fn groove(beat:f64,step:f64,timing:f64,accents:f64)->Indices {
    let slot=floor((beat+1e-8f64)/step);
    return Indices{timing:number.remainder(slot,timing),accent:number.remainder(slot,accents)};
}
pub fn delay(offset:f64,time:f64)->f64 {return offset+time;}
pub fn next_choke(at:f64,following:f64,prior:f64)->f64 {
    return if following>at {following} else {prior};
}
pub fn choke(saved:f64,next:f64)->f64 {return math.min(saved,next);}
pub fn stop(release:f64,start:f64,seconds:f64)->f64 {return math.max(release,start)+seconds;}

record Gate {first:f64,duration:f64,cropped:Bool,}
pub fn gate(start:f64,time:f64,duration:f64,end:f64,rate:f64,clip:Bool,shifted:Bool)->Gate {
    let limit=if clip {math.max(end,time+duration)} else {end};
    let held=math.min(duration,limit-time);
    return Gate{first:number.negate(floor(number.negate(start*rate-1e-7f64))),duration:if shifted {held+time-start} else {held},
        cropped:limit<time+duration-1e-8f64};
}
record Bounds {natural:f64,limited:f64,}
pub fn bounds(start:f64,duration:f64,choke_at:f64,held:f64,limit:f64)->Bounds {
    let natural=math.min(choke_at,start+duration);
    return Bounds{natural:natural,limited:math.min(natural,start+held+limit)};
}
pub fn end_frame(time:f64,rate:f64)->f64 {return number.negate(floor(number.negate(time*rate)));}
pub fn release_fade(natural:f64,limited:f64,end:f64,limit:f64)->f64 {
    return if limited<natural && end==limited {math.min(0.02f64,math.max(0.004f64,limit*0.5f64))} else {0f64};
}
pub fn seconds(frame:f64,rate:f64)->f64 {return frame/rate;}
pub fn extend(end:f64,start:f64)->f64 {return end-start;}
pub fn past(end:f64,choke_at:f64,clip:f64)->Bool {return end>math.min(choke_at,clip);}
fn clamp(x:f64)->f64 {return math.max(0f64,math.min(1f64,x));}
fn ramp(x:f64)->f64 {return math.sin(1.5707963267948966f64*clamp(x));}
record Frame {t:f64,index:f64,fade:f64,placement:f64,attack:f64,release:f64,}
record Fades {kind:u32,span:f64,gain:f64,entry:Bool,at:f64,duration:f64,attack:f64,release:f64,}
pub fn frame(at:f64,first:f64,rate:f64,start:f64,end:f64,f:Fades)->Frame {
    let time=at/rate;
    let t=math.max(0f64,time-start);
    let remaining=end-time;
    let fade=if f.kind==2 {ramp(remaining/f.span)} else {if f.kind==1 {clamp(remaining*250f64)} else {1f64}};
    let placement=if f.entry {f.gain*ramp((time-f.at)/f.duration)} else {f.gain};
    let attack=if number.truthy(f.attack) {ramp(t/f.attack)} else {1f64};
    let release=if number.truthy(f.release) {ramp(remaining/f.release)} else {1f64};
    return Frame{t:t,index:at-first,fade:fade,placement:placement,attack:attack,release:release};
}
pub fn render(signal:f64,f:Frame)->f64 {return signal*f.fade*f.placement*f.attack*f.release;}

record Tail {start:f64,end:f64,span:f64,}
record Cut {slot:u32,stop:f64,}
pub fn tail(rows:List<Tail>,release:f64,end:f64)->Cut {
    var cut:Cut=Cut{slot:0,stop:end};
    var i:u32=0;
    var searching:Bool=!(end<=release);
    for row in rows {
        i=i+1;
        if searching && !(row.end<=release) {
            if row.start>=end {searching=false;}
            let finish=stop(release,row.start,row.span);
            if searching && finish<end {
                cut=Cut{slot:i,stop:finish};
                searching=false;
            }
        }
    }
    return cut;
}
record Voice {slot:u32,end:f64,last:f64,release:f64,}
pub fn voice(start:f64,duration:f64,choke_at:f64,held:f64,limit:f64,
    rows:List<Tail>,notated:f64,rate:f64)->Voice {
    let b=bounds(start,duration,choke_at,held,limit);
    let cut=tail(rows,notated,b.limited);
    return Voice{slot:cut.slot,end:cut.stop,last:end_frame(cut.stop,rate),
        release:release_fade(b.natural,b.limited,cut.stop,limit)};
}
pub fn fade_kind(v:Voice,choke_at:f64,fade:f64)->u32 {
    if v.slot!=0 {return 2;}
    if choke_at!=v.end {return 0;}
    return if number.truthy(fade) {2} else {1};
}
pub fn sounding_frame(at:f64,first:f64,v:Voice)->Bool {return !(at<first || at>=v.last);}

pub fn in_edit(windows:List<Span>,beat:f64)->Bool {
    var result:Bool=false;
    for row in windows {result=result || inside(beat,row.from,row.to);}
    return result;
}
// Mutable lane arrays are host-owned. Request only the adjacent row needed
// to advance or rewind, retaining the insertion order of simultaneous starts.
record Cursor {index:u32,forward:Bool,done:Bool,value:f64,}
pub fn seek(i:u32,forward:Bool,frame:f64,start:f64,end:f64,a:f64,b:f64,next:f64)->Cursor {
    if !forward && i>0 && start>frame {return Cursor{index:i-1,forward:false,done:false,value:1f64};}
    if next<=frame {return Cursor{index:i+1,forward:true,done:false,value:1f64};}
    let x=if start<=frame {gain(a,b,start,end,frame)} else {1f64};
    return Cursor{index:i,forward:true,done:true,value:x};
}
pub fn combine(values:List<f64>)->f64 {return foldl(values,1f64,fn(x)=>fn(g)=>g*x);}
