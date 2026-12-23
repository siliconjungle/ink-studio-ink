module StudioAnimationDomains;
import "animation_raised.ink" as raised;
import "animation_events.ink" as events;
import "js_math.ink" as math;
import "js_number.ink" as number;

// Clock parents are indices in declaration order during validation, and
// indices in parent-first order while advancing. Roots use the table size.
record Topology {indices:List<u32>,status:u32,at:u32,}
record Walk {state:Buffer<u32>,order:Buffer<u32>,failure:Topology,}
record Path {state:Buffer<u32>,failure:Topology,nodes:Buffer<u32>,cursor:u32,}
fn invalid(status:u32,id:u32)->Topology {return Topology{indices:[],status:status,at:id};}
fn ascend(parents:List<u32>,p:Path)->Path {
    let n=length(parents);
    let mark=p.state.at_or(p.cursor,2);
    if mark==1 {return Path{..p,failure:invalid(2,p.cursor)};}
    let next=parents.at_or(p.cursor,n);
    let failure=if next>n {invalid(3,p.cursor)} else {p.failure};
    return Path{state:p.state.set(p.cursor,1),failure:failure,nodes:p.nodes.push(p.cursor),cursor:next};
}
fn visit(parents:List<u32>,prior:Walk,id:u32)->Walk {
    let start=Path{state:prior.state,failure:prior.failure,nodes:Buffer.empty(),cursor:id};
    let path=repeat_until(33,start,fn(p)=>p.failure.status!=0||p.state.at_or(p.cursor,2)>1,
        fn(i)=>fn(p)=>ascend(parents,p));
    var state:Buffer<u32>=path.state;
    var order:Buffer<u32>=prior.order;
    var failure:Topology=path.failure;
    if path.nodes.len()==33&&path.cursor!=length(parents)&&failure.status==0 {failure=invalid(1,id);}
    var height:u32=state.at_or(path.cursor,1);
    let sequence=path.nodes.freeze();
    var i:u32=length(sequence);
    for node in sequence {
        i=i-1;
        height=height+1;
        if height>34&&failure.status==0 {failure=invalid(1,id);}
        let index=sequence.at_or(i,length(parents));
        state=state.set(index,height);
        order=order.push(index);
    }
    return Walk{state:state,order:order,failure:failure};
}
pub fn topology(parents:List<u32>)->Topology {
    var walk:Walk=Walk{state:buffer_fill(length(parents),0),order:Buffer.empty(),failure:invalid(0,0)};
    var id:u32=0;
    for parent in parents {
        walk=visit(parents,walk,id);
        id=id+1;
    }
    return Topology{indices:walk.order.freeze(),status:walk.failure.status,at:walk.failure.at};
}

record Settings {
    parent:u32,rate:f64,paused:Bool,fps:f64,step:f64,maxSteps:f64,drop:Bool,start:f64,simulation:Bool,
}
record Clock {time:f64,requested:f64,sampleTime:f64,phase:f64,tick:f64,dropped:f64,compensation:f64,}
record Source {config:Settings,clock:Clock,}
record Prepared {status:u32,start:f64,clock:Clock,}
record Cue {domain:u32,time:f64,duration:f64,amount:f64,enabled:Bool,}
record Wall {end:f64,compensation:f64,valid:Bool,}
record Live {config:Settings,clock:Clock,budget:f64,limited:Bool,delta:f64,effective:f64,}
record Draft {status:u32,rows:List<Live>,}
record Frame {clock:Clock,first:f64,dt:f64,sampleDt:f64,limited:Bool,}
record Update {status:u32,rows:List<Frame>,remaining:List<u32>,}
record Span {duration:f64,at:f64,final:Bool,takeTick:f64,}
record Step {tick:f64,time:f64,dt:f64,}
record View {index:f64,backlog:f64,steps:List<Step>,active:List<u32>,}
record Target {status:u32,end:f64,}

fn safe(n:f64)->Bool {return math.abs(n)<=9007199254740991f64&&floor(n)==n;}
fn settings_valid(s:Settings)->Bool {
    return s.rate>=0f64&&s.rate<=64f64&&s.fps>=0f64&&s.fps<=240f64&&
        (s.step==0f64||(s.step>=1e-6f64&&s.step<=60f64&&s.fps==0f64))&&
        safe(s.maxSteps)&&s.maxSteps>=1f64&&s.maxSteps<=240f64&&raised.domain_time(s.start);
}
pub fn prepare(s:Settings)->Prepared {
    let tick=if s.step==0f64 {0f64} else {number.round(s.start/s.step)};
    let aligned=s.step==0f64||(safe(tick)&&raised.domain_near(s.start/s.step,tick));
    let start=if s.step==0f64 {s.start} else {tick*s.step};
    let sample=if s.fps==0f64 {start} else {raised.domain_floor(start*s.fps)/s.fps};
    let clock=Clock{time:start,requested:start,sampleTime:sample,phase:0f64,tick:tick,dropped:0f64,compensation:0f64};
    let status:u32=if !settings_valid(s) {1} else {if !aligned {2} else {0}};
    return Prepared{status:status,start:start,clock:clock};
}
pub fn consistent(s:Settings,c:Clock)->Bool {
    let sample=(c.sampleTime-c.phase)*s.fps;
    let aligned=if s.fps==0f64 {raised.domain_near(c.sampleTime,c.time)}
        else {raised.domain_near(sample,number.round(sample))};
    return raised.domain_time(c.time)&&raised.domain_time(c.requested)&&raised.domain_time(c.sampleTime)&&
        raised.domain_time(c.phase)&&raised.domain_time(c.dropped)&&is_finite(c.compensation)&&
        c.requested>=c.time-1e-8f64&&c.sampleTime<=c.time+1e-8f64&&c.phase<=c.sampleTime+1e-8f64&&
        aligned&&safe(c.tick)&&c.tick>=0f64&&(s.step==0f64||raised.domain_near(c.time,c.tick*s.step));
}
pub fn stamp(wall:f64,compensation:f64,seconds:f64)->Wall {
    let dt=seconds-compensation;
    let end=wall+dt;
    let valid=seconds>=0f64&&seconds<=1e6f64&&raised.domain_time(wall+seconds);
    return Wall{end:end,compensation:end-wall-dt,valid:valid};
}
pub fn take_start(wall:f64,start:f64)->Bool {return start>=wall&&start-wall<=1e6f64;}
pub fn locked(row:Source,wall:f64,dt:f64,tick:f64,root:Bool,cued:Bool)->Bool {
    let s=row.config;
    return s.step==dt&&root&&s.start==0f64&&s.rate==1f64&&!s.paused&&!s.drop&&
        raised.domain_near(row.clock.requested,wall)&&row.clock.tick<=tick&&!cued;
}
fn active(cue:Cue,at:f64)->Bool {return cue.enabled&&at>=cue.time&&at<cue.time+cue.duration;}
fn locals(settings:List<Settings>,cues:List<Cue>,at:f64)->List<f64> {
    var factors:Buffer<f64>=Buffer.empty();
    for s in settings {factors=factors.push(if s.paused {0f64} else {s.rate});}
    for c in cues {
        if active(c,at) {
            let updated=factors.at_or(c.domain,0f64)*c.amount;
            factors=factors.set(c.domain,updated);
        }
    }
    return factors.freeze();
}
pub fn rates(settings:List<Settings>,cues:List<Cue>,at:f64)->List<f64> {
    let local=locals(settings,cues,at);
    var out:Buffer<f64>=Buffer.empty();
    for s in settings {
        let value=local.at_or(out.len(),0f64)*out.at_or(s.parent,1f64);
        out=out.push(value);
    }
    return out.freeze();
}
fn boundaries(wall:f64,end:f64,cues:List<Cue>)->List<f64> {
    var raw:Buffer<f64>=buffer([wall,end]);
    for c in cues {
        if c.enabled {
            if c.time>wall&&c.time<end {raw=raw.push(c.time);}
            let right=c.time+c.duration;
            if right>wall&&right<end {raw=raw.push(right);}
        }
    }
    let times=raw.freeze();
    let sorted=events.order(times);
    var points:Buffer<f64>=Buffer.empty();
    var last:f64=0f64;
    for id in sorted {
        let t=times.at_or(id,wall);
        if points.len()==0||t!=last {points=points.push(t);}
        last=t;
    }
    if points.len()==1 {points=points.push(last);}
    return points.freeze();
}
fn begin(item:Source)->Live {
    return Live{config:item.config,clock:item.clock,budget:item.config.maxSteps,limited:false,delta:0f64,effective:0f64};
}
fn request(c:Clock,dt:f64)->Clock {
    let corrected=dt-c.compensation;
    let next=c.requested+corrected;
    return Clock{..c,requested:next,compensation:next-c.requested-corrected};
}
fn fixed(row:Live,c:Clock,target:f64,rate:f64)->Live {
    let s=row.config;
    let due=math.max(0f64,target-c.tick);
    let count=if rate>0f64 {math.min(due,row.budget)} else {0f64};
    let tick=c.tick+count;
    let now=tick*s.step;
    let limited=rate>0f64&&due>count;
    let drop=limited&&s.drop;
    let discarded=if drop {(due-count)*s.step} else {0f64};
    let updated=Clock{..c,time:now,tick:tick,requested:c.requested-discarded,
        dropped:c.dropped+discarded,compensation:if drop {0f64} else {c.compensation}};
    return Live{config:s,clock:updated,budget:row.budget-count,limited:row.limited||limited,delta:now-c.time,effective:rate};
}
fn target_tick(s:Settings,c:Clock,span:Span)->f64 {
    let estimated=raised.domain_floor(c.requested/s.step);
    if !s.simulation||span.takeTick<0f64 {return estimated;}
    return if span.final {span.takeTick} else {math.min(span.takeTick,estimated)};
}
fn segment(before:List<Live>,settings:List<Settings>,cues:List<Cue>,span:Span)->Draft {
    let local=locals(settings,cues,span.at);
    var out:Buffer<Live>=Buffer.empty();
    var status:u32=0;
    for row in before {
        let id=row.config.parent;
        let parent=out.at_or(id,row);
        let factor=local.at_or(out.len(),0f64);
        let rate=factor*(if id<out.len() {parent.effective} else {1f64});
        let dt=(if id<out.len() {parent.delta} else {span.duration})*factor;
        if !raised.domain_time(row.clock.requested+dt)&&status==0 {status=1;}
        let next=request(row.clock,dt);
        if row.config.step==0f64 {
            let c=Clock{..next,time:next.requested};
            out=out.push(Live{..row,clock:c,delta:dt,effective:rate});
        } else {
            let target=target_tick(row.config,next,span);
            if !safe(target)&&status==0 {status=2;}
            out=out.push(fixed(row,next,target,rate));
        }
    }
    return Draft{status:status,rows:out.freeze()};
}
fn finish(row:Live,before:Clock)->Frame {
    let c=row.clock;
    let fps=row.config.fps;
    let sample=if fps==0f64 {c.time} else {c.phase+raised.domain_floor((c.time-c.phase)*fps)/fps};
    return Frame{clock:Clock{..c,sampleTime:sample},first:before.tick,limited:row.limited,
        dt:math.max(0f64,c.time-before.time),sampleDt:math.max(0f64,sample-before.sampleTime)};
}
fn remaining(cues:List<Cue>,end:f64)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var index:u32=0;
    for c in cues {
        if c.time+c.duration>end {out=out.push(index);}
        index=index+1;
    }
    return out.freeze();
}
pub fn advance(source:List<Source>,cues:List<Cue>,wall:f64,end:f64,takeTick:f64)->Update {
    let points=boundaries(wall,end,cues);
    let settings=source.map(fn(s)=>s.config);
    var draft:Draft=Draft{status:0,rows:source.map(fn(s)=>begin(s))};
    var prior:f64=points.at_or(0,wall);
    var i:u32=1;
    for point in points.drop(1) {
        let width=point-prior;
        let at=if width==0f64 {point} else {prior+width/2f64};
        let span=Span{duration:width,at:at,final:i==length(points)-1,takeTick:takeTick};
        if draft.status==0 {draft=segment(draft.rows,settings,cues,span);}
        prior=point;
        i=i+1;
    }
    return complete(draft,source,cues,end);
}
fn complete(draft:Draft,source:List<Source>,cues:List<Cue>,end:f64)->Update {
    if draft.status!=0 {return Update{status:draft.status,rows:[],remaining:[]};}
    var out:Buffer<Frame>=Buffer.empty();
    var status:u32=0;
    for row in draft.rows {
        let fallback=Source{config:row.config,clock:row.clock};
        let frame=finish(row,source.at_or(out.len(),fallback).clock);
        let c=frame.clock;
        if !raised.domain_time(c.time)||!raised.domain_time(c.sampleTime)||!safe(c.tick) {
            status=3;
        }
        out=out.push(frame);
    }
    return Update{status:status,rows:out.freeze(),remaining:remaining(cues,end)};
}
pub fn view(s:Settings,row:Frame,id:u32,cues:List<Cue>,wall:f64)->View {
    let c=row.clock;
    let index=if s.fps==0f64 {c.tick} else {raised.domain_floor((c.sampleTime-c.phase)*s.fps)};
    var activeIds:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for cue in cues {
        if cue.domain==id&&active(cue,wall) {activeIds=activeIds.push(i);}
        i=i+1;
    }
    // Every emitted fixed tick is contiguous. Store just its lower bound
    // in the session and materialize the public step array only on read.
    let count=number.uint32(c.tick-row.first);
    let ticks=buffer_fill(count,0f64).freeze().map_indexed(fn(j)=>fn(v)=>row.first+f64_from_u32(j)+1f64);
    let steps=ticks.map(fn(t)=>Step{tick:t,time:t*s.step,dt:s.step});
    return View{index:index,backlog:math.max(0f64,c.requested-c.time),steps:steps,active:activeIds.freeze()};
}
pub fn synced(first:f64,second:f64)->Bool {return raised.domain_near(first,second);}
pub fn target(step:f64,sourceStep:f64,dt:f64,time:f64,current:f64,tick:f64,maxSteps:f64)->Target {
    if !raised.domain_near(sourceStep,step) {return Target{status:1,end:tick};}
    if !(current<=time+1e-8f64) {return Target{status:2,end:tick};}
    return Target{status:0,end:math.min(number.round(time/dt),tick+maxSteps)};
}
