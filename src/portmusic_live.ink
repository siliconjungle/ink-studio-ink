module StudioMusicLive;
import "portmusic_raised.ink" as r;
import "js_math.ink" as m;

fn normalized(x:f64)->Bool {return x>=0f64 && x<=1f64;}
pub fn bands(gains:List<f64>)->Bool {
    return length(gains)==3 && normalized(gains.at_or(0,0f64)) &&
        normalized(gains.at_or(1,0f64)) && normalized(gains.at_or(2,0f64));
}
pub fn layer(gain:f64,ramp:f64)->Bool {return normalized(gain) && ramp>=0f64 && ramp<=60f64;}
pub fn ramp_valid(ramp:f64)->Bool {return ramp>=0f64 && ramp<=30f64;}
record Filter {low:f64,upper:f64,}
pub fn filter(rate:f64)->Filter {return Filter{low:r.filter_step(350f64,rate),upper:r.filter_step(2600f64,rate)};}
record Envelope {from:List<f64>,target:List<f64>,startFrame:f64,endFrame:f64,}
pub fn gains(e:Envelope,frame:f64)->List<f64> {
    let u=r.progress(r.Shape_progress_0{startFrame:e.startFrame,endFrame:e.endFrame},frame);
    return e.from.map_indexed(fn(i)=>fn(x)=>r.interpolate(x,e.target.at_or(i,0f64),u));
}
record Stamp {time:f64,serial:f64,serialKnown:Bool,timeKnown:Bool,}
record Update {stale:Bool,changed:Bool,envelope:Envelope,}
pub fn update(e:Envelope,prev:Stamp,next:Stamp,values:List<f64>,frame:f64,ramp:f64,rate:f64)->Update {
    let stale=next.time<prev.time || (next.timeKnown==prev.timeKnown && (!next.timeKnown || next.time==prev.time) &&
        next.serialKnown && prev.serialKnown && next.serial<=prev.serial);
    let same=e.target.at_or(0,0f64)==values.at_or(0,0f64) && e.target.at_or(1,0f64)==values.at_or(1,0f64) &&
        e.target.at_or(2,0f64)==values.at_or(2,0f64);
    if stale || same {return Update{stale:stale,changed:false,envelope:e};}
    let row=Envelope{from:gains(e,frame),target:values,startFrame:frame,endFrame:frame+r.snap(ramp,rate)};
    return Update{stale:false,changed:true,envelope:row};
}
pub fn process(e:Envelope,frame:f64,state:r.Shape_bands_0,left:f64,right:f64,f:Filter)->r.Shape_bands_1 {
    let x=gains(e,frame);
    return r.bands(state,left,right,x.at_or(0,0f64),x.at_or(1,0f64),x.at_or(2,0f64),f.low,f.upper);
}

record Space {gain:f64,attack:f64,hold:f64,release:f64,}
pub fn space(gain:f64,attack:f64,hold:f64,release:f64,rate:f64)->Space {
    return Space{gain:gain,attack:r.snap(attack,rate),hold:r.snap(hold,rate),release:r.snap(release,rate)};
}
pub fn snap(t:f64,rate:f64)->f64 {return r.snap(t,rate);}
pub fn window(prev:List<r.Shape_window_gain_0>,s:Space,frame:f64)->r.Shape_window_0 {
    let start=if length(prev)==0 {1f64} else {r.window_gain(prev.at_or(0,
        r.Shape_window_gain_0{from:1f64,target:1f64,startFrame:0f64,attackEnd:0f64,releaseStart:0f64,endFrame:0f64}),frame)};
    return r.window(start,s.gain,frame,s.attack,s.hold,s.release);
}
record Mix {gain:f64,expired:List<u32>,}
pub fn level(rows:List<r.Shape_window_gain_0>,frame:f64)->Mix {
    var removed:Buffer<u32>=Buffer.empty();
    var gain:f64=1f64;
    var i:u32=0;
    for row in rows {
        if frame>=row.endFrame {removed=removed.push(i);}
        else {gain=m.min(gain,r.window_gain(row,frame));}
        i=i+1;
    }
    return Mix{gain:gain,expired:removed.freeze()};
}
pub fn expiry(time:f64,after:f64)->f64 {return time+after;}
pub fn offer(frame:f64,end:f64,count:u32,budget:f64)->u32 {
    if frame>end {return 1;}
    return if f64_from_u32(count)>=budget {2} else {0};
}
pub fn eligible(position:f64,start:f64,at:f64,frame:f64,stop:f64)->Bool {
    return position>=start && at>=frame && at<stop;
}
record Action {kind:u32,wake:f64,ready:f64,}
pub fn action(frame:f64,end:f64,at:f64,wake:f64,last:f64,cooldown:f64)->Action {
    let ready=last+cooldown;
    if frame>end {return Action{kind:1,wake:wake,ready:ready};}
    if at>frame {return Action{kind:2,wake:m.min(m.min(wake,at),end+1f64),ready:ready};}
    return Action{kind:if frame<ready {3} else {0},wake:wake,ready:ready};
}
pub fn opening(t:f64,start:f64,end:f64,rate:f64)->Bool {return t>=start && t<=end-1f64/rate;}

// Stable ordering by frame and original index. The packed key keeps ties
// deterministic across asynchronously delivered replay blocks.
pub fn schedule(times:List<f64>,origin:f64,rate:f64)->List<u32> {
    let keys=times.map_indexed(fn(i)=>fn(t)=>wrapping_shl(
        u64_from_f64(r.snap(t-origin,rate)).fold(fn(k)=>k,fn(unit)=>0),14) | word_widen_u32_to_u64(i));
    return keys.sort().map(fn(key)=>word_narrow_u64_to_u32(key & 16383));
}
pub fn arrivals(times:List<f64>,origin:f64,rate:f64)->List<f64> {
    return times.map(fn(t)=>r.snap(t-origin,rate));
}
record Block {stop:u32,size:f64,prefetch:f64,}
pub fn block(times:List<f64>,event:u32,cursor:f64,frames:f64,to:f64,size:f64,page:f64)->Block {
    let end=m.min(frames,to);
    if cursor>=end {return Block{stop:event,size:0f64,prefetch:0f64};}
    let stop=repeat_until(length(times),event,fn(i)=>i>=length(times) || !(times.at_or(i,0f64)<=cursor),
        fn(k)=>fn(i)=>i+1);
    let n=m.min(m.min(size,end-cursor),times.at_or(stop,frames)-cursor);
    return Block{stop:stop,size:n,prefetch:m.max(n,page*2f64)};
}
record Arrival {index:u32,observedAt:f64,}
pub fn arrivals_before(times:List<f64>,offset:f64,end:f64)->List<Arrival> {
    let rows=times.map_indexed(fn(i)=>fn(t)=>Arrival{index:i,observedAt:t+offset});
    return rows.filter(fn(row)=>row.observedAt<end);
}

// Stable radix passes keep the original index as a tie breaker. Nonnegative
// time and serial values sort by their binary64 bits, normalizing -0 first.
record Event {time:f64,serial:f64,}
fn sortable(x:f64)->u64 {return if x==0f64 {0} else {f64_bits(x)};}
fn key(e:Event,pass:u32,rank:u32)->u64 {
    let bits=if pass<2 {sortable(e.serial)} else {sortable(e.time)};
    let part=if pass==0 || pass==2 {bits & 4294967295} else {wrapping_shr(bits,32)};
    return wrapping_shl(part,32) | word_widen_u32_to_u64(rank);
}
fn radix(rows:List<Event>,order:List<u32>,pass:u32)->List<u32> {
    let empty=Event{time:0f64,serial:0f64};
    let keys=order.map_indexed(fn(i)=>fn(j)=>key(rows.at_or(j,empty),pass,i));
    return keys.sort().map(fn(k)=>order.at_or(word_narrow_u64_to_u32(k),0));
}
pub fn order(rows:List<Event>)->List<u32> {
    let start=rows.map_indexed(fn(i)=>fn(e)=>i);
    return repeat_until(4,start,fn(s)=>false,fn(i)=>fn(s)=>radix(rows,s,i));
}
pub fn resolved(time:f64,at:f64,end:f64)->Bool {return at>=time && at<=end+1e-8f64;}
