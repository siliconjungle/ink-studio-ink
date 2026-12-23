module StudioAnimationStates;
import "rig.ink" as rig;
import "js_math.ink" as math;
import "js_number.ink" as number;
import "animation_events.ink" as events;

// An input occupies one slot for its lifetime. Numeric and boolean values
// are disjoint channels, with guard types checked when the graph is built.
record Test {slot:u32,op:String,value:f64,}
record Rule {from:u32,to:u32,wild:Bool,trigger:u32,after:f64,blend:f64,guards:List<Test>,}
record Choice {state:u32,changed:Bool,blend:f64,}
record Cursor {state:u32,entered:f64,now:f64,blend:f64,started:Bool,}
record Frame {age:f64,time:f64,amount:f64,mix:Bool,}
record Clip {duration:f64,loop:Bool,times:List<f64>,}
record Hit {id:u32,time:f64,}
record Batch {valid:Bool,rows:List<Hit>,}
record Step {valid:Bool,changed:Bool,cursor:Cursor,source:Frame,hits:List<Hit>,}
record Channel {mode:String,from:List<f64>,to:List<f64>,}

pub fn initial(id:u32)->Cursor {
    return Cursor{state:id,entered:0f64,now:0f64,blend:0f64,started:false};
}
fn compare(v:f64,g:Test)->Bool {
    if g.op=="eq" {return v==g.value;}
    if g.op=="ne" {return v!=g.value;}
    if g.op=="lt" {return v<g.value;}
    if g.op=="lte" {return v<=g.value;}
    if g.op=="gt" {return v>g.value;}
    return v>=g.value;
}
fn accepts(r:Rule,values:List<f64>,triggered:List<Bool>)->Bool {
    var active:Bool=triggered.at_or(r.trigger,false);
    for g in r.guards {active=active&&compare(values.at_or(g.slot,0f64),g);}
    return active;
}
fn transition(c:Cursor,age:f64,rules:List<Rule>,values:List<f64>,raised:List<Bool>)->Choice {
    var choice:Choice=Choice{state:c.state,changed:false,blend:c.blend};
    for r in rules {
        if !choice.changed&&c.state!=r.to&&(r.wild||r.from==c.state)&&age>=r.after&&accepts(r,values,raised) {
            choice=Choice{state:r.to,changed:true,blend:r.blend};
        }
    }
    return choice;
}
fn collect(a:Clip,entered:f64,from:f64,to:f64,cycle:f64,rows:Buffer<Hit>)->Buffer<Hit> {
    var hits:Buffer<Hit>=rows;
    var index:u32=0;
    for at in a.times {
        let time=cycle*a.duration+at;
        if time>from&&time<=to {hits=hits.push(Hit{id:index,time:entered+time});}
        index=index+1;
    }
    return hits;
}
// The cycle guard applies to the difference of the inclusive endpoints.
// End cues precede start cues when the next cycle lands on the same tick.
fn cues(a:Clip,entered:f64,from:f64,to:f64)->Batch {
    if length(a.times)==0||to<from {return Batch{valid:true,rows:[]};}
    let loops=a.loop&&a.duration>0f64;
    let start=if loops {from/a.duration} else {0f64};
    let stop=if loops {to/a.duration} else {0f64};
    let first=if loops {math.max(0f64,floor(start))} else {0f64};
    let last=if loops {floor(stop)} else {0f64};
    if !is_finite(last)||last>9007199254740991f64||last-first>f64_from_u32(events.budget()) {
        return Batch{valid:false,rows:[]};
    }
    let count=number.uint32(last-first+1f64);
    let empty:Buffer<Hit>=Buffer.empty();
    let emitted=repeat_until(count,empty,fn(out)=>false,
        fn(i)=>fn(out)=>collect(a,entered,from,to,first+f64_from_u32(i),out));
    return Batch{valid:true,rows:emitted.freeze()};
}
pub fn entry(a:Clip,c:Cursor)->List<Hit> {
    return cues(a,c.entered,0f64-1e-8f64,0f64).rows;
}
pub fn frame(c:Cursor,duration:f64,loop:Bool)->Frame {
    let age=c.now-c.entered;
    let time=if loop&&duration>0f64 {number.remainder(age,duration)} else {age};
    let active=age<c.blend;
    return Frame{age:age,time:time,amount:if active {age/c.blend} else {1f64},mix:active};
}
pub fn advance(c:Cursor,time:f64,a:Clip,rules:List<Rule>,values:List<f64>,raised:List<Bool>)->Step {
    let from=if c.started {c.now-c.entered} else {0f64-1e-8f64};
    let pending=cues(a,c.entered,from,time-c.entered);
    let sample=frame(Cursor{..c,now:time},a.duration,a.loop);
    let next=transition(c,sample.age,rules,values,raised);
    let out=Cursor{state:next.state,entered:if next.changed {time} else {c.entered},
        now:time,blend:next.blend,started:true};
    return Step{valid:pending.valid,changed:next.changed,cursor:out,source:sample,hits:pending.rows};
}
fn interpolate(mode:String,a:f64,b:f64,t:f64)->f64 {
    if mode=="radians" {
        let d=b-a;
        return rig.mix(a,a+math.atan2(math.sin(d),math.cos(d)),t);
    }
    if mode=="positive"&&a>0f64 {return math.exp(rig.mix(math.log(a),math.log(b),t));}
    return rig.mix(a,b,t);
}
fn apply(channel:Channel,t:f64)->List<f64> {
    if length(channel.from)!=length(channel.to) {return channel.to;}
    return channel.to.map_indexed(fn(i)=>fn(v)=>interpolate(channel.mode,channel.from.at_or(i,v),v,t));
}
pub fn blend(channels:List<Channel>,amount:f64)->List<List<f64>> {
    return channels.map(fn(c)=>apply(c,amount));
}
