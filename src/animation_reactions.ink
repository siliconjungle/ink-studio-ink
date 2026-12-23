module StudioAnimationReactions;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "rig.ink" as r;

// Catalog rows and the expression payload belong to Studio. The returned
// index allows the host to reuse the actual catalog object for a match.
pub fn reaction(ids:List<String>,id:String)->u32 {
    var index:u32=0;
    var found:Bool=false;
    for name in ids {
        found=found||name==id;
        if !found {index=index+1;}
    }
    return index;
}
record Request {intensity:f64,sequence:f64,queued:Bool,drop:Bool,clear:Bool,}
record Advance {age:f64,remainder:f64,complete:Bool,}
pub fn request(k:f64,enqueue:Bool,active:Bool,count:u32,sequence:f64)->Request {
    let intensity=if is_finite(k) {math.max(0.25f64,math.min(1.5f64,k))} else {1f64};
    let queued=enqueue&&active;
    return Request{intensity:intensity,sequence:if queued {sequence} else {sequence+1f64},
        queued:queued,drop:queued&&count>=6,clear:!enqueue};
}
// Resolve one boundary at a time. The next reaction may have been
// re-authored in the catalog while queued, so the host rebinds its spec.
pub fn advance(age:f64,duration:f64,dt:f64)->Advance {
    let left=duration-age;
    if dt<left {return Advance{age:age+dt,remainder:0f64,complete:false};}
    return Advance{age:age,remainder:dt-left,complete:true};
}
pub fn blocked(now:f64,start:f64,duration:f64,priority:f64,incoming:f64)->Bool {
    return now-start<duration&&priority>incoming;
}
record Combat {age:f64,complete:Bool,wobble:f64,}
pub fn combat(now:f64,start:f64,duration:f64,kind:String)->Combat {
    let age=now-start;
    let frequency=if kind=="hurt" {22f64} else {6f64};
    let gain=if kind=="hurt" {7f64} else {3f64};
    let wobble=math.sin(age*frequency)*math.exp(-age*2f64)*gain;
    return Combat{age:age,complete:age>=duration,wobble:wobble};
}

record Gesture {headX:f64,headTilt:f64,bodyY:f64,armLift:f64,armSpread:f64,}
fn pulse(time:f64,a:f64,b:f64)->f64 {
    return r.smooth((time-a)/0.18f64)*(1f64-r.smooth((time-b)/0.35f64));
}
fn gesture(t:f64,id:String)->Gesture {
    if id=="love"||id=="nervous" {
        let glance=pulse(t,0.02f64,0.62f64);
        let shy=pulse(t,0.42f64,1.55f64);
        return Gesture{headX:5f64*glance-4f64*shy,headTilt:-0.07f64*glance+0.07f64*shy,
            bodyY:4f64*shy,armLift:0.1f64*shy,armSpread:-0.12f64*shy};
    }
    if id=="confused"||id=="missing-plank"||id=="empty-bowl" {
        let shrug=pulse(t,0.3f64,1.1f64);
        return Gesture{headX:0f64,headTilt:-0.06f64*pulse(t,0.02f64,0.35f64),
            bodyY:-5f64*shrug,armLift:0.22f64*shrug,armSpread:0.14f64*shrug};
    }
    if id=="proud"||id=="delight"||id=="idea" {
        return Gesture{headX:0f64,headTilt:0.07f64*pulse(t,0.65f64,1.1f64),
            bodyY:3f64*pulse(t,0.8f64,1.3f64),armLift:0f64,armSpread:0f64};
    }
    return Gesture{headX:0f64,headTilt:0f64,bodyY:0f64,armLift:0f64,armSpread:0f64};
}
pub fn accent(t:f64,id:String,intensity:f64,strength:f64)->Gesture {
    let out=gesture(t,id);
    let g=intensity*strength;
    return Gesture{headX:out.headX*g,headTilt:out.headTilt*g,bodyY:out.bodyY*g,
        armLift:out.armLift*g,armSpread:out.armSpread*g};
}

record State {time:f64,hold:f64,hit:Bool,effort:Bool,finished:Bool,}
record Tick {state:State,events:List<String>,}
pub fn clock(duration:f64,progress:f64,contact:f64,effort:f64)->State {
    let phase=if number.truthy(progress) {progress} else {0f64};
    return State{time:phase*duration,hold:0f64,hit:phase>=contact,effort:phase>=effort,finished:false};
}
pub fn phase(time:f64,duration:f64)->f64 {
    return math.min(1f64,time/duration);
}
pub fn tick(c:State,dt:f64,duration:f64,contact:f64,effort:f64,hitStop:f64)->Tick {
    if c.finished {return Tick{state:c,events:[]};}
    let step=math.max(0f64,dt);
    let used=if c.hold>0f64 {math.min(c.hold,step)} else {0f64};
    let next=c.time+(step-used);
    let effortNow=!c.effort&&next>=duration*effort;
    let impact=!c.hit&&next>=duration*contact;
    let time=if impact {duration*contact} else {math.min(duration,next)};
    let done=!impact&&time>=duration;
    var out:Buffer<String>=Buffer.empty();
    if effortNow {out=out.push("effort");}
    if impact {out=out.push("contact");}
    if done {out=out.push("finish");}
    let hold=if impact {hitStop} else {c.hold-used};
    let state=State{time:time,hold:hold,hit:c.hit||impact,effort:c.effort||effortNow,finished:done};
    return Tick{state:state,events:out.freeze()};
}
