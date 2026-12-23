module StudioAnimationStage;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "animation_events.ink" as events;
import "animation_raised.ink" as raised;

record Frame {dt:f64,time:f64,}
record Stamp {frame:f64,epoch:f64,}
record Route {epoch:f64,time:f64,seen:Bool,}
record Invoke {frame:Frame,after:Route,}
record Schedule {before:Route,updates:List<Invoke>,}
record Loop {phase:u32,cursor:u32,}
record Action {kind:u32,index:u32,next:Loop,}
record Color {key:f64,index:u32,}
record Search {lo:u32,hi:u32,}

pub fn local(dt:f64,time:f64,origin:f64)->Frame {
    return Frame{dt:m.clamp(dt,0f64,0.05f64),time:time-origin};
}
pub fn sampled(previous:Stamp,next:Stamp,dt:f64,time:f64)->Frame {
    let repeated=previous.frame==next.frame&&previous.epoch==next.epoch;
    return Frame{dt:if repeated {0f64} else {dt},time:time};
}
pub fn cloth(time:f64,origin:f64)->f64 {return time-origin;}
pub fn air_time(time:f64,origin:f64)->f64 {return time+origin;}
pub fn route()->Route {return Route{epoch:-1f64,time:0f64,seen:false};}
fn call(route:Route,dt:f64,t:f64)->Invoke {
    return Invoke{frame:Frame{dt:dt,time:t},after:Route{epoch:route.epoch,time:t,seen:true}};
}
// The first sample of an epoch belongs to each routed system. Fixed
// clocks drain unseen ticks only, while variable clocks send a single
// sample with the elapsed interval since this particular system last ran.
pub fn schedule(prior:Route,epoch:f64,t:f64,dt:f64,fixed:Bool,steps:List<Frame>)->Schedule {
    let before=if prior.epoch==epoch {prior} else {Route{epoch:epoch,time:0f64,seen:false}};
    var calls:Buffer<Invoke>=Buffer.empty();
    if fixed {
        var state:Route=before;
        if length(steps)==0&&!state.seen {calls=calls.push(call(state,0f64,t));}
        for step in steps {
            if !state.seen||step.time>state.time {
                let update=call(state,step.dt,step.time);
                calls=calls.push(update);
                state=update.after;
            }
        }
    } else {
        if !before.seen||before.time!=t {
            let elapsed=if before.seen {math.max(0f64,t-before.time)} else {dt};
            calls=calls.push(call(before,elapsed,t));
        }
    }
    return Schedule{before:before,updates:calls.freeze()};
}

// The host performs a single callback per action. Reading the live system
// and queue lengths at each transition preserves insertions made by a
// callback, including a painter requesting a repaint of a later row.
pub fn begin(systems:u32)->Loop {return Loop{phase:0,cursor:systems};}
fn action(kind:u32,index:u32,phase:u32,cursor:u32)->Action {
    return Action{kind:kind,index:index,next:Loop{phase:phase,cursor:cursor}};
}
pub fn next(state:Loop,systems:u32,queued:u32)->Action {
    if state.phase==0&&state.cursor>0 {return action(0,state.cursor-1,0,state.cursor-1);}
    let update:u32=if state.phase==1 {state.cursor} else {0};
    if state.phase<=1&&update<systems {return action(1,update,1,update+1);}
    let paint:u32=if state.phase==2 {state.cursor} else {0};
    if state.phase<=2&&paint<queued {return action(2,paint,2,paint+1);}
    if state.phase<=2 {return action(3,0,3,0);}
    if state.cursor<systems {return action(4,state.cursor,3,state.cursor+1);}
    return action(5,0,4,0);
}
pub fn step_enabled(separate:Bool,independent:Bool)->Bool {return !separate||!independent;}
pub fn unpack(color:f64)->r.Point {
    let g=color/256f64;
    let b=color/65536f64;
    return r.point(number.remainder(color,256f64)/255f64,number.remainder(floor(g),256f64)/255f64,floor(b)/255f64);
}
fn byte(value:f64)->f64 {return number.round(m.clamp(value,0f64,1f64)*255f64);}
pub fn pack(v:r.Point)->f64 {return raised.frame_color([byte(v.x),byte(v.y),byte(v.z)]);}
pub fn palette(colors:List<f64>)->List<Color> {
    let keys=colors.map(fn(value)=>raised.palette_color(value));
    let order=events.order(keys);
    return order.map(fn(i)=>Color{key:keys.at_or(i,0f64),index:i});
}
fn narrow(s:Search,palette:List<Color>,at:f64)->Search {
    let mid=s.lo+quot_or(s.hi-s.lo,2,0);
    let item=palette.at_or(mid,Color{key:0f64,index:255});
    return if item.key<=at {Search{..s,lo:mid}} else {Search{..s,hi:mid}};
}
// Stable ordering and a right-biased lookup follow the last occurrence
// of a repeated palette key. Unknown colors use the public 255 sentinel.
fn lookup(palette:List<Color>,color:f64)->u32 {
    let start=Search{lo:0,hi:length(palette)};
    let s=repeat_until(32,start,fn(q)=>q.hi<=q.lo+1,fn(i)=>fn(q)=>narrow(q,palette,color));
    let hit=palette.at_or(s.lo,Color{key:0f64,index:255});
    return if hit.key==color {hit.index} else {255};
}
pub fn indices(palette:List<Color>,colors:List<f64>)->List<u32> {
    return colors.map(fn(v)=>lookup(palette,v));
}
