module StudioAnimationSequence;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_timing.ink" as timing;
import "animation_raised.ink" as raised;
import "js_number.ink" as number;
import "js_math.ink" as math;

record Step {first:f64,last:f64,duration:f64,ease:String,start:f64,end:f64,}
record Edge {dt:f64,pose:f64,near:f64,samples:List<f64>,}
record Interval {lo:f64,hi:f64,}
record Cue {time:f64,span:f64,}
record Timed {inside:Bool,time:f64,duration:f64,}
record Playback {valid:Bool,time:f64,cycle:f64,index:u32,sourceTime:f64,finished:Bool,}
record Event {id:u32,time:f64,cycle:f64,}
record Window {valid:Bool,first:f64,count:u32,}
record Section {start:f64,end:f64,duration:f64,delta:f64,}
record Candidate {frames:f64,time:f64,}
record Choice {valid:Bool,gain:f64,cost:f64,improvement:f64,}
record Channel {name:String,root:Bool,width:u32,values:List<List<f64>>,}
record Errors {pose:f64,velocity:f64,}
record Report {score:f64,quality:String,poseGap:f64,velocityGap:f64,rootGap:f64,sourceRootGap:f64,}
record Contact {valid:Bool,offset:r.Point,}
record Edit {first:u32,end:u32,same:Bool,}

pub fn valid(first:f64,last:f64,duration:f64,source:f64)->Bool {
    return first>=0f64&&last<=source&&last>first&&duration>=1e-6f64&&is_finite(duration);
}
pub fn span(first:f64,last:f64)->f64 {return last-first;}
pub fn trimmed(step:Step,first:f64,last:f64)->f64 {
    return step.duration*(last-first)/(step.last-step.first);
}
pub fn end(start:f64,duration:f64)->f64 {return start+duration;}
fn source(step:Step,elapsed:f64)->f64 {
    if elapsed<=0f64 {return step.first;}
    if elapsed>=step.duration {return step.last;}
    return step.first+(step.last-step.first)*timing.ease(elapsed/step.duration,step.ease,[]);
}
fn invert(s:Interval,name:String,value:f64)->Interval {
    let mid=(s.lo+s.hi)/2f64;
    return if timing.ease(mid,name,[])<value {Interval{..s,lo:mid}} else {Interval{..s,hi:mid}};
}
fn authored(step:Step,time:f64)->f64 {
    if time<=step.first {return step.start;}
    if time>=step.last {return step.end;}
    let u=(time-step.first)/(step.last-step.first);
    if step.ease=="linear" {return step.start+u*step.duration;}
    let initial=Interval{lo:0f64,hi:1f64};
    let result=repeat_until(52,initial,fn(s)=>false,fn(i)=>fn(s)=>invert(s,step.ease,u));
    return step.start+result.hi*step.duration;
}
fn convert(step:Step,cue:Cue)->Timed {
    if !(cue.time>=step.first&&cue.time<=step.last) {return Timed{inside:false,time:0f64,duration:0f64};}
    let time=authored(step,cue.time);
    let duration=if cue.span>=0f64 {authored(step,math.min(step.last,cue.time+cue.span))-time} else {-1f64};
    return Timed{inside:true,time:time,duration:duration};
}
pub fn map_times(step:Step,cues:List<Cue>)->List<Timed> {return cues.map(fn(c)=>convert(step,c));}
fn ceiling(x:f64)->f64 {let neg=0f64-x;let down:f64=floor(neg);return 0f64-down;}
pub fn edge(step:Step,outgoing:Bool,takeFeet:Bool,fps:f64)->Edge {
    let dt=math.min(1f64/fps,step.duration/2f64);
    let at=if outgoing {step.duration} else {0f64};
    let sign=if outgoing {-1f64} else {1f64};
    let span=math.min(0.1f64,step.duration/2f64);
    let count=math.max(2f64,ceiling(span*fps));
    let n:u32=if takeFeet&&step.duration>=0.10f64 {number.uint32(count)+1} else {0};
    let samples=buffer_fill(n,0f64).freeze().map_indexed(fn(i)=>fn(x)=>source(step,at+sign*(f64_from_u32(i)*span/count)));
    return Edge{dt:dt,pose:source(step,at),near:source(step,at+sign*dt),samples:samples};
}
fn sample(c:Channel,pose:u32,axis:u32,rest:f64)->f64 {
    let values=c.values.at_or(pose,[]);
    return values.at_or(axis,values.at_or(0,rest));
}
fn difference(a:f64,b:f64,rot:Bool)->f64 {return if rot {raised.short_angle(a,b)} else {b-a};}
fn channel_gap(c:Channel,left:f64,right:f64,height:f64)->Errors {
    let rot=c.name=="rot";
    let units=if c.name=="pos" {height} else {if rot {180f64} else {1f64}};
    let rest=if raised.multiplies(c.name) {1f64} else {0f64};
    var pose:f64=0f64;
    var velocity:f64=0f64;
    var i:u32=0;
    let axes:Buffer<u32>=buffer_fill(c.width,0);
    for axis in axes.freeze() {
        let a=sample(c,0,i,rest);
        let before=sample(c,1,i,rest);
        let b=sample(c,2,i,rest);
        let after=sample(c,3,i,rest);
        if !c.root||c.name!="pos"||i==1 {
            let gap=difference(a,b,rot)/units;
            pose=pose+gap*gap;
        }
        let incoming=difference(before,a,rot)/left;
        let outgoing=difference(b,after,rot)/right;
        let speed=(outgoing-incoming)/units;
        velocity=velocity+speed*speed;
        i=i+1;
    }
    return Errors{pose:pose,velocity:velocity};
}
fn gaps(channels:List<Channel>,left:f64,right:f64,height:f64)->Errors {
    var pose:f64=0f64;
    var velocity:f64=0f64;
    var peak:f64=0f64;
    var count:f64=0f64;
    for c in channels {
        let e=channel_gap(c,left,right,height);
        if !(e.pose<1e-12f64&&e.velocity<1e-12f64) {
            peak=math.max(peak,sqrt(e.pose));
            pose=pose+e.pose;
            velocity=velocity+e.velocity;
            count=count+1f64;
        }
    }
    if count==0f64 {return Errors{pose:0f64,velocity:0f64};}
    return Errors{pose:math.max(sqrt(pose/count),peak*0.65f64),velocity:sqrt(velocity/count)};
}
fn values(p:r.Point)->List<f64> {return [p.x,p.y,p.z];}
fn distance(a:r.Point,b:r.Point)->f64 {return raised.sequence_distance(values(a),values(b));}
fn xz(a:r.Point,b:r.Point)->r.Point {
    let delta=raised.sequence_xz(values(a),values(b));
    return r.point(delta.at_or(0,0f64),0f64,delta.at_or(2,0f64));
}
pub fn translate(a:r.Point,b:r.Point)->r.Point {return r.add(a,b);}
pub fn alignment(a:r.Point,b:r.Point,source:Bool)->r.Point {
    return if source {r.zero()} else {xz(a,b)};
}
pub fn planted(q:r.Point,anchor:r.Point,y:f64,height:f64)->Bool {
    return is_finite(y)&&math.abs(q.y-y)<=height*0.018f64&&distance(q,anchor)<=height*0.014f64;
}
pub fn match_foot(a:r.Point,b:r.Point,offset:r.Point,height:f64)->Contact {
    let valid=math.abs(a.y-b.y)<=height*0.018f64&&distance(a,b)<=height*0.22f64;
    return Contact{valid:valid,offset:r.add(offset,xz(a,b))};
}
pub fn handoff(channels:List<Channel>,left:f64,right:f64,height:f64,a:r.Point,b:r.Point,offset:r.Point)->Report {
    let root=distance(a,r.add(b,offset));
    let e=gaps(channels,left,right,height);
    let error=0.62f64*r.sat(e.pose*3f64)+0.28f64*r.sat(e.velocity*0.45f64)+0.1f64*r.sat(root/height*2f64);
    let score=number.round((1f64-error)*100f64);
    let quality=if score>=80f64 {"clean"} else {if score>=54f64 {"workable"} else {"wide"}};
    return Report{score:score,quality:quality,poseGap:e.pose,velocityGap:e.velocity,rootGap:root,sourceRootGap:distance(a,b)};
}
pub fn travel(last:r.Point,offset:r.Point,first:r.Point)->r.Point {return xz(r.add(last,offset),first);}
pub fn position(base:r.Point,offset:r.Point,travel:r.Point,start:r.Point,mode:String,cycle:f64)->r.Point {
    if mode=="loop" {return r.point(start.x,base.y,start.z);}
    return r.add(base,if mode=="travel-loop" {m.mad(offset,travel,cycle)} else {offset});
}
pub fn playback(steps:List<Step>,duration:f64,time:f64,once:Bool)->Playback {
    let elapsed=math.max(0f64,time);
    let ratio=elapsed/duration;
    var cycle:f64=if once {0f64} else {floor(ratio)};
    var phase:f64=if once {math.min(duration,elapsed)} else {math.max(0f64,elapsed-cycle*duration)};
    if !once&&phase>=duration-math.min(duration*1e-9f64,1e-10f64) {
        cycle=cycle+1f64;
        phase=0f64;
    }
    var index:u32=0;
    for row in steps {if phase>=row.end&&index+1<length(steps) {index=index+1;}}
    let fallback=Step{first:0f64,last:0f64,start:0f64,end:0f64,duration:1f64,ease:"linear"};
    let step=steps.at_or(index,fallback);
    return Playback{valid:cycle<=9007199254740991f64,time:phase,cycle:cycle,index:index,
        sourceTime:source(step,phase-step.start),finished:once&&phase==duration};
}
pub fn window(from:f64,to:f64,duration:f64,once:Bool)->Window {
    let left=from/duration;
    let right=to/duration;
    let first=if once {0f64} else {math.max(0f64,floor(left)-1f64)};
    let last=if once {0f64} else {floor(right)+1f64};
    return Window{valid:last<=9007199254740991f64&&last-first<=2048f64,first:first,count:number.uint32(last-first+1f64)};
}
pub fn events(times:List<f64>,from:f64,to:f64,duration:f64,first:f64,index:u32)->List<Event> {
    let cycle=first+f64_from_u32(index);
    var out:Buffer<Event>=Buffer.empty();
    var i:u32=0;
    for at in times {
        let time=at+cycle*duration;
        if time>from&&time<=to {out=out.push(Event{id:i,time:time,cycle:cycle});}
        i=i+1;
    }
    return out.freeze();
}
pub fn candidates(step:Step,sourceDuration:f64,fps:f64,radius:u32,outgoing:Bool)->List<Candidate> {
    let minimum=math.min(step.last-step.first,2f64/fps);
    var out:Buffer<Candidate>=Buffer.empty();
    for i in 0..25 {
        if i<=2*radius {
            let frames=f64_from_u32(i)-f64_from_u32(radius);
            let time=(if outgoing {step.last} else {step.first})+frames/fps;
            let first=if outgoing {step.first} else {time};
            let last=if outgoing {time} else {step.last};
            if first>=0f64&&last<=sourceDuration&&last-first>=minimum-1e-9f64 {
                out=out.push(Candidate{frames:frames,time:time});
            }
        }
    }
    return out.freeze();
}
pub fn choice(a:f64,b:f64,score:f64,previous:f64,priorGain:f64,priorCost:f64)->Choice {
    let cost=math.abs(a)+math.abs(b);
    let improvement=score-previous;
    let gain=improvement-0.4f64*cost;
    let valid=improvement>=6f64&&gain>=3f64&&(gain>priorGain||(gain==priorGain&&cost<priorCost));
    return Choice{valid:valid,gain:gain,cost:cost,improvement:improvement};
}
pub fn section(start:f64,end:f64,duration:f64,previous:f64)->Section {
    let lo=math.max(0f64,start-0.18f64);
    let hi=math.min(duration,end+0.18f64);
    return Section{start:lo,end:hi,duration:hi-lo,delta:duration-previous};
}
pub fn loop_time(start:f64,width:f64,elapsed:f64)->f64 {
    let phase=number.remainder(elapsed,width);
    return start+(if phase<0f64 {phase+width} else {phase});
}
pub fn weakest(scores:List<f64>)->u32 {
    var lowest:f64=math.infinity();
    var best:u32=0;
    var i:u32=0;
    for score in scores {
        if score<lowest {lowest=score;best=i;}
        i=i+1;
    }
    return best;
}
pub fn edited(prefix:List<Bool>,suffix:List<Bool>,old:u32)->Edit {
    let n=length(prefix);
    var head:u32=0;
    var tail:u32=0;
    var i:u32=0;
    for same in prefix {
        if same&&head==i {head=head+1;}
        i=i+1;
    }
    var j:u32=0;
    for same in suffix {
        if same&&tail==j&&tail+head<n&&tail+head<old {tail=tail+1;}
        j=j+1;
    }
    let first=if head<n {head} else {n-1};
    return Edit{first:first,end:if first+1>n-tail {first+1} else {n-tail},same:head==n&&n==old};
}
