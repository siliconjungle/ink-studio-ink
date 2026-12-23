module StudioPortPixelClock;

import "pixel_timeline.ink" as timeline;
import "js_number.ink" as n;
import "js_math.ink" as m;

record Clock { order:List<u32>,ends:List<f64>,duration:f64,tolerance:f64,loop:Bool,tag:Bool,issue:String, }
fn error(message:String)->Clock {
    return Clock{order:[],ends:[],duration:0f64,tolerance:0f64,loop:false,tag:false,issue:message};
}
pub fn duration(times:List<f64>)->f64 { return foldl(times,0f64,fn(dt)=>fn(s)=>s+dt); }
pub fn frame_duration(fps:f64)->f64 { return 1f64/fps; }
pub fn plan(durations:List<f64>,first:u32,last:u32,direction:String,repeat_count:u32,loop:Bool,tag:Bool)->Clock {
    let reverse=direction=="reverse" || direction=="ping-pong-reverse";
    let bounce=first!=last && (direction=="ping-pong" || direction=="ping-pong-reverse");
    let passes=if repeat_count!=0 { repeat_count } else { if bounce { 2 } else { 1 } };
    let count=(last-first+1)*passes-(if bounce { passes-1+(if loop { 1 } else { 0 }) } else { 0 });
    if count>65536 { return error("A finite playback tag can contain up to 65,536 frame exposures"); }
    let range=timeline.Playback{first:first,last:last,reverse:reverse,bounce:bounce,loop:loop,passes:passes};
    let empty:Buffer<u32>=Buffer.empty();
    let order=repeat_until(passes,empty,fn(o)=>false,fn(i)=>fn(o)=>timeline.exposure_pass(range,i,o)).freeze();
    return schedule(durations,order,loop,tag);
}
fn schedule(durations:List<f64>,order:List<u32>,loop:Bool,tag:Bool)->Clock {
    let count=length(order);
    var total:f64=0f64;
    var smallest:f64=m.infinity();
    var fractional:Bool=false;
    var ends:Buffer<f64>=Buffer.empty();
    var issue:String="";
    var i:u32=0;
    for id in order {
        let dt=durations.at_or(id,0f64);
        let next=total+dt;
        if tag && !(next>total && next<=9007199254740991f64) {
            issue="Playback steps need positive durations within the safe time range";
        }
        if !tag && (!(next>total) && i+1<count || !is_finite(next)) { issue="Sprite playback times must increase by frame"; }
        if !tag && !is_finite(total) { issue="Sprite playback needs finite times and positive durations"; }
        smallest=m.min(dt,smallest);
        fractional=fractional || floor(dt)!=dt;
        total=next;
        ends=ends.push(next);
        i=i+1;
    }
    let eps=8.881784197001252e-16f64;
    let tol=if tag { if fractional { m.min(smallest*1e-7f64,total*eps) } else { 0f64 } }
        else { m.min(total*1e-7f64,m.max(1f64,total)*eps) };
    return Clock{order:order,ends:ends.freeze(),duration:total,tolerance:tol,loop:loop,tag:tag,issue:issue};
}
fn finite(t:f64)->f64 { return if is_finite(t) { t } else { 0f64 }; }
fn wrapped(t:f64,span:f64,eps:f64)->f64 {
    let value=n.remainder(t,span);
    let adjusted=if value<0f64 { value+span } else { value };
    return if span-adjusted<=eps { 0f64 } else { adjusted };
}
pub fn at(clock:Clock,time:f64,phase:f64)->u32 {
    let t=finite(finite(time)+phase);
    let age=if clock.loop { wrapped(t,clock.duration,clock.tolerance) } else { t };
    if clock.tag && age<=0f64 { return clock.order.at_or(0,0); }
    var lo:u32=0;
    var hi:u32=length(clock.ends)-1;
    for i in 0..16 {
        if lo<hi {
            let mid=wrapping_shr(lo+hi,1);
            if age+clock.tolerance<clock.ends.at_or(mid,0f64) { hi=mid; } else { lo=mid+1; }
        }
    }
    return clock.order.at_or(lo,0);
}
record Layout { columns:f64,width:f64,height:f64, }
pub fn atlas(width:f64,height:f64,count:f64)->Layout {
    let minimum=ceil(count/floor(8192f64/height));
    let columns=m.min(m.min(count,floor(8192f64/width)),m.max(minimum,ceil(sqrt(count*height/width))));
    return Layout{columns:columns,width:width*columns,height:height*ceil(count/columns)};
}
record Rect { x:f64,y:f64,width:f64,height:f64, }
pub fn frame(i:f64,columns:f64,width:f64,height:f64)->Rect {
    return Rect{x:n.remainder(i,columns)*width,y:floor(i/columns)*height,width:width,height:height};
}
pub fn pivot(x:f64,y:f64)->List<f64> { return [x+0.5f64,y+0.5f64]; }
pub fn period_ok(start:f64,period:f64,duration:f64,repeatable:Bool)->Bool {
    return is_finite(start+duration) && (!repeatable || (period>0f64 && period>=duration-8.881784197001252e-16f64*m.max(1f64,duration)));
}
pub fn age(time:f64,start:f64,period:f64,duration:f64)->f64 {
    let eps=m.min(duration*1e-6f64,m.max(1f64,m.max(duration,period))*8.881784197001252e-16f64);
    let elapsed=finite(time)-start;
    if !is_finite(elapsed) || elapsed< -eps { return -1f64; }
    let v=m.max(0f64,elapsed);
    let age=if period>0f64 { wrapped(v,period,eps) } else { v };
    return if age<duration-eps { age } else { -1f64 };
}
pub fn shifted(t:f64,phase:f64)->f64 { return t+phase; }
pub fn offsets(points:List<List<f64>>,time:f64,period:f64)->List<f64> {
    let rest=if period>0f64 { n.remainder(time,period) } else { time };
    let t=if rest<0f64 && period>0f64 { rest+period } else { rest };
    var lo:u32=0;
    var hi:u32=length(points);
    for i in 0..8 {
        if hi-lo>1 {
            let mid=wrapping_shr(lo+hi,1);
            if points.at_or(mid,[]).at_or(0,0f64)<=t { lo=mid; } else { hi=mid; }
        }
    }
    let a=points.at_or(lo,[]);
    let start=a.at_or(0,0f64);
    let x=a.at_or(1,0f64);
    let y=a.at_or(2,0f64);
    if t<=start || hi==length(points) { return [x,y]; }
    let b=points.at_or(hi,[]);
    let f=(t-start)/(b.at_or(0,0f64)-start);
    return [n.round(x+(b.at_or(1,0f64)-x)*f),n.round(y+(b.at_or(2,0f64)-y)*f)];
}
