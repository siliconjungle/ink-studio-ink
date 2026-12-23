module StudioAnimationTimeline;
import "animation_raised.ink" as raised;
import "animation_events.ink" as events;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

record Window {active:Bool,start:f64,end:f64,wraps:Bool,}
record Position {time:f64,part:u32,window:Window,}
record Cursor {stage:String,at:Position,direction:u32,}
record Editor {cursor:Cursor,focus:u32,previous:Position,}
record Plan {time:f64,held:Bool,motion:Bool,polish:Bool,}
record Handoff {lead:f64,settle:f64,after:Bool,}
record Placement {start:f64,duration:f64,}
record Take {index:u32,start:f64,end:f64,duration:f64,}
record Lane {overlap:Bool,takes:List<Take>,}
record Draw {index:u32,elapsed:f64,baked:Bool,retime:Bool,}

pub fn valid_stage(stage:String)->Bool {
    return stage=="block"||stage=="spline"||stage=="polish";
}
pub fn inside(time:f64,duration:f64)->Bool {
    return is_finite(time)&&time>=0f64&&time<=duration;
}
fn span(w:Window,duration:f64)->f64 {
    return if w.wraps {duration-w.start+w.end} else {w.end-w.start};
}
pub fn window(w:Window,duration:f64)->Bool {
    return inside(w.start,duration)&&inside(w.end,duration)&&span(w,duration)>0f64;
}
pub fn initial()->Editor {
    let off=Window{active:false,start:0f64,end:0f64,wraps:false};
    let at=Position{time:0f64,part:0,window:off};
    return Editor{cursor:Cursor{stage:"block",at:at,direction:0},focus:0,previous:at};
}
pub fn set(state:Editor,c:Cursor)->Editor {return Editor{..state,cursor:c};}
pub fn restore(c:Cursor,focus:u32,previous:Position)->Editor {
    return Editor{cursor:c,focus:focus,previous:previous};
}
pub fn focus(state:Editor,c:Cursor,id:u32)->Editor {
    let previous=if state.focus==0 {state.cursor.at} else {state.previous};
    return restore(c,id,previous);
}
pub fn clear(state:Editor)->Editor {
    let c=state.cursor;
    let at=if state.focus==0 {c.at} else {state.previous};
    return restore(Cursor{..c,at:at},0,at);
}
pub fn time_at(c:Cursor,elapsed:f64,duration:f64)->f64 {
    let w=c.at.window;
    if !w.active {return m.clamp(c.at.time+elapsed,0f64,duration);}
    let next=w.start+raised.timeline_mod(elapsed,span(w,duration));
    return if w.wraps&&next>=duration {next-duration} else {next};
}
// Blocking uses held poses. Polish applies accepted corrections, cloth
// and effects together unless the editor requests the original frame.
pub fn evaluate(time:f64,duration:f64,stage:String,before:Bool)->Plan {
    return Plan{time:m.clamp(time,0f64,duration),held:stage=="block",motion:stage!="block",
        polish:stage=="polish"&&!before};
}
pub fn contact_key(stage:String,corrections:u32)->String {
    if stage=="block" {return "block";}
    return if corrections==0 {"spline"} else {"corrected"};
}
pub fn handoff(time:f64,reach:f64,end:f64)->Handoff {
    return Handoff{lead:time-reach,settle:end-time,after:end>time};
}
pub fn corrections(enabled:List<Bool>)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var index:u32=0;
    for flag in enabled {
        if flag {out=out.push(index);}
        index=index+1;
    }
    return out.freeze();
}
pub fn lane(rows:List<Placement>,duration:f64)->Lane {
    let order=events.order(rows.map(fn(row)=>row.start));
    var takes:Buffer<Take>=Buffer.empty();
    var last:f64=0f64;
    var overlap:Bool=false;
    for index in order {
        let row=rows.at_or(index,Placement{start:0f64,duration:0f64});
        if row.start<last {overlap=true;}
        last=math.min(duration,row.start+row.duration);
        takes=takes.push(Take{index:index,start:row.start,end:last,duration:row.duration});
    }
    return Lane{takes:takes.freeze(),overlap:overlap};
}
pub fn draw(takes:List<Take>,time:f64,polish:Bool)->Draw {
    var current:Take=takes.at_or(0,Take{index:0,start:0f64,end:0f64,duration:0f64});
    var active:Bool=false;
    for take in takes {
        if take.start<=time {
            current=take;
            active=true;
        }
    }
    let baked=polish&&active;
    let local=time-current.start;
    let elapsed=if baked {math.min(local,current.duration)} else {0f64};
    return Draw{index:current.index,elapsed:elapsed,baked:baked,retime:baked&&local<current.duration};
}
