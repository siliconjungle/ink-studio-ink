module Studio.AnimationClock;
import "animation_timecode.ink" as tc;
import "portgraph_timeline.ink" as graph;
import "animation_layers.ink" as mixer;
import "geometry_math.ink" as m;

// The typed interface keeps authored fractions through cue ordering, cuts
// and wrapping. Only ordinary clip timestamps pass through decimal seconds.
record Spec {phase:tc.Ratio,cues:List<graph.Cue>,}
record Clock {schedule:graph.Schedule,segments:List<graph.Segment>,}
fn digits(x:f64)->tc.Integer {
    var n:f64=m.abs(x);
    var out:Buffer<u32>=Buffer.empty();
    while n>=1f64 limit 80 {
        let next=floor(n/10000f64);
        out=out.push(u32_from_f64(n-next*10000f64).fold(fn(v)=>v,fn(unit)=>0));
        n=next;
    }
    return tc.Integer{negative:x<0f64,digits:out.freeze()};
}
pub fn read(value:f64)->tc.Ratio {
    if !is_finite(value) {return tc.Ratio{n:digits(0f64),d:digits(0f64)};}
    var unit:f64=1f64;
    var power:u32=0;
    var n:f64=m.abs(value);
    while n!=floor(n) && power<307 limit 308 {
        unit=unit*10f64;
        power=power+1;
        n=m.abs(value)*unit;
        let nearest=floor(n+0.5f64);
        if nearest/unit==m.abs(value) {n=nearest;}
    }
    return tc.decimal(digits(if value<0f64 {-n} else {n}),power,true);
}
fn scalar(a:tc.Integer)->f64 {
    var v:f64=0f64;
    var i:u32=length(a.digits);
    for unused in a.digits {
        i=i-1;
        v=v*10000f64+f64_from_u32(a.digits.at_or(i,0));
    }
    return if a.negative {-v} else {v};
}
pub fn seconds(a:tc.Ratio)->f64 {return scalar(a.n)/scalar(a.d);}
pub fn cue(time:f64,rate:Option<f64>,seek:Option<f64>,parent:Bool)->graph.Cue {
    return graph.Cue{at:read(time),rate:read(rate.fold(fn(x)=>x,fn(unit)=>0f64)),change:rate!=None,
        seek:read(seek.fold(fn(x)=>x,fn(unit)=>0f64)),jump:parent || seek!=None,parent:parent};
}
fn fraction(x:tc.Ratio)->Bool {
    return !x.d.negative && length(x.d.digits)>0 && x.d.digits.at_or(length(x.d.digits)-1,0)!=0 &&
        foldl(x.n.digits,true,fn(d)=>fn(ok)=>ok && d<10000) && foldl(x.d.digits,true,fn(d)=>fn(ok)=>ok && d<10000);
}
fn validRate(x:f64)->Bool {return x==0f64 || (x>=0.00001f64 && x<=100000f64);}
fn valid(c:graph.Cue)->Bool {
    if !fraction(c.at) || (c.change && !fraction(c.rate)) || (c.jump && !c.parent && !fraction(c.seek)) {return false;}
    return (c.change || c.jump) && (!c.parent || c.jump) && m.abs(seconds(c.at))<=1e9f64 &&
        (!c.change || validRate(seconds(c.rate))) && (!c.jump || c.parent || m.abs(seconds(c.seek))<=1e9f64);
}
pub fn compileClock(spec:Spec,start:tc.Ratio,end:tc.Ratio,delay:tc.Ratio,rate:tc.Ratio,mode:String,reverse:Bool)->Result<Clock,String> {
    if length(spec.cues)>4096 || !fraction(start) || !fraction(end) || !fraction(delay) || !fraction(rate) || !fraction(spec.phase) ||
        !foldl(spec.cues,true,fn(c)=>fn(ok)=>ok && valid(c)) {return Err("Invalid animation clock time or cue");}
    if !(m.abs(seconds(spec.phase))<=1e9f64) || !(m.abs(seconds(delay))<=1e6f64) ||
        !validRate(seconds(rate)) || tc.compare(start,end)>=0f64 || !(mode=="loop" || mode=="hold" || mode=="pingpong") {
        return Err("Invalid animation clock");
    }
    let first=graph.Segment{at:delay,rate:rate,phase:spec.phase,cut:0};
    let order=graph.graph_timeOrder(spec.cues.map(fn(c)=>c.at));
    var prior:graph.Segment=first;
    var rows:Buffer<graph.Segment>=Buffer.empty();
    var ok:Bool=true;
    let empty=cue(0f64,None,None,false);
    for index in order {
        let c=spec.cues.at_or(index,empty);
        let step=graph.graph_segment(prior,delay,c,rows.len());
        ok=ok && !step.duplicate;
        prior=if step.roundPhase {graph.Segment{..step.segment,phase:read(seconds(step.segment.phase))}} else {step.segment};
        rows=rows.push(prior);
    }
    if !ok {return Err("Invalid or duplicate animation clock cue");}
    return Ok(Clock{schedule:graph.graph_schedule(start,end,first,mode,reverse),segments:rows.freeze()});
}
pub fn fit(spec:Spec,a:mixer.Interval)->Result<Clock,String> {
    if !is_finite(a.first) || !is_finite(a.last) || !is_finite(a.start) || !is_finite(a.stop) || a.start>=a.stop {
        return Err("Invalid clock interval");
    }
    let first=read(a.first);
    let last=read(a.last);
    let delay=read(a.start);
    let speed=if a.auto {tc.div(tc.sub(last,first),tc.sub(read(a.stop),delay))} else {read(a.speed)};
    return compileClock(spec,first,last,delay,speed,if a.loop {"loop"} else {"hold"},false);
}
pub fn sample(clock:Clock,time:tc.Ratio)->graph.Sample {
    return graph.graph_at(clock.schedule,clock.segments,time);
}
