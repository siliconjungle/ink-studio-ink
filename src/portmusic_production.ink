module StudioMusicProduction;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "portmusic_clock.ink" as clock;
import "portmusic_effects.ink" as fx;

fn clamp(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
fn db(x:f64)->f64 {return m.pow(10f64,x/20f64);}
fn coefficient(rate:f64,hz:f64)->f64 {return 1f64-m.exp(-6.283185307179586f64*m.min(rate*0.49f64,hz)/rate);}
pub fn valid_ratio(a:f64,b:f64)->Bool {return clock.valid_ratio(a,b);}
pub fn time(index:f64,rate:f64)->f64 {return index/rate;}
record Desk {gain:f64,pan:f64,send:f64,low:f64,high:f64,rate:f64,depth:f64,release:f64,}
pub fn desk(gain:f64,master:f64,layer:f64,pan:f64,send:f64,low:f64,high:f64,rate:f64,depth:f64,release:f64)->Desk {
    return Desk{gain:gain*master*layer,pan:pan,send:send,low:coefficient(rate,low),high:coefficient(rate,high),
        rate:rate,depth:depth,release:release};
}
record Filters {lowL:f64,lowR:f64,highL:f64,highR:f64,}
pub fn clear()->Filters {return Filters{lowL:0f64,lowR:0f64,highL:0f64,highR:0f64};}
record Shape {from:f64,to:f64,fade:f64,value:f64,}
fn amount(t:f64,s:Shape)->f64 {
    let edge=m.min(t-s.from,s.to-t);
    return if n.truthy(s.fade) {clamp(edge/s.fade)} else {1f64};
}
record Automation {gain:f64,pan:f64,cutoff:f64,active:Bool,}
record Anchor {active:Bool,time:f64,velocity:f64,clock:f64,}
record Tick {filters:Filters,l:f64,r:f64,}
pub fn tick(d:Desk,s:Filters,l:f64,r:f64,time:f64,ride:Shape,a:Automation,duck:Anchor)->Tick {
    let cutoff=if a.active {coefficient(d.rate,a.cutoff)} else {d.low};
    let gain=d.gain*db(ride.value*amount(time,ride));
    let hl=s.highL+(l-s.highL)*d.high;
    let hr=s.highR+(r-s.highR)*d.high;
    let ll=s.lowL+(l-hl-s.lowL)*cutoff;
    let lr=s.lowR+(r-hr-s.lowR)*cutoff;
    let dt=duck.clock-duck.time;
    let atten=if duck.active && dt>=0f64 && dt<6f64*d.release {
        db(n.negate(d.depth)*duck.velocity*clamp(dt/0.005f64)*m.exp(n.negate(dt)/d.release))
    } else {1f64};
    let volume=gain*atten*(if a.active {db(a.gain)} else {1f64});
    let pan=if a.active {a.pan} else {d.pan};
    return Tick{filters:Filters{lowL:ll,lowR:lr,highL:hl,highR:hr},
        l:ll*volume*sqrt((1f64-pan)/2f64),r:lr*volume*sqrt((1f64+pan)/2f64)};
}
record Space {l:f64,r:f64,amount:f64,farL:f64,farR:f64,farCutoff:f64,}
pub fn space(rate:f64,l:f64,r:f64,farL:f64,farR:f64,pole:f64,t:f64,row:Shape,active:Bool,filter:Bool,reset:Bool)->Space {
    let mix=if active {amount(t,row)} else {0f64};
    let c=if reset {coefficient(rate,row.value)} else {pole};
    let a=if reset {l} else {farL};
    let b=if reset {r} else {farR};
    let left=if filter {a+(l-a)*c} else {a};
    let right=if filter {b+(r-b)*c} else {b};
    return Space{l:if filter {l+(left-l)*mix} else {l},r:if filter {r+(right-r)*mix} else {r},amount:mix,
        farL:left,farR:right,farCutoff:c};
}
record Send {from:f64,to:f64,a:f64,b:f64,active:Bool,}
record Output {l:f64,r:f64,send:f64,}
pub fn output(d:Desk,s:Space,t:f64,span:Send,wetL:f64,wetR:f64,echo:Bool,hasDepth:Bool,depth:f64)->Output {
    let base=if span.active {span.a+(span.b-span.a)*clamp((t-span.from)/(span.to-span.from))} else {d.send};
    let send=if hasDepth {base+(depth-base)*s.amount} else {base};
    return Output{l:if echo {s.l+wetL} else {s.l},r:if echo {s.r+wetR} else {s.r},send:send};
}
record Block {samples:List<f64>,filters:Filters,}
pub fn process(d:Desk,initial:Filters,input:List<f64>)->Block {
    let ride=Shape{from:0f64,to:0f64,fade:0f64,value:0f64};
    let a=Automation{gain:0f64,pan:0f64,cutoff:0f64,active:false};
    let duck=Anchor{active:false,time:0f64,velocity:0f64,clock:0f64};
    var state:Filters=initial;
    var samples:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for item in input {
        if (i&1)==0 {
            let step=tick(d,state,item,input.at_or(i+1,0f64),0f64,ride,a,duck);
            state=step.filters;
            samples=samples.push(step.l).push(step.r).push(d.send).push(0f64);
        }
        i=i+1;
    }
    return Block{samples:samples.freeze(),filters:state};
}
record Plan {size:f64,valid:Bool,}
pub fn plan(begin:f64,stop:f64,lanes:f64,session:Bool,stems:Bool)->Plan {
    let count=stop-begin;
    let frames=if session {stop+count*2f64} else {stop*2f64+count*(if stems {lanes+2f64} else {1f64})};
    return Plan{size:count,valid:count>0f64 && frames*2f64<=36000000f64 && stop*lanes<=48000000f64};
}
record Region {active:Bool,first:f64,last:f64,}
pub fn region(begin:f64,stop:f64,first:f64,last:f64)->Region {
    let start=m.max(begin,first);
    return Region{active:last>start,first:start-begin,last:m.min(stop,last)-begin};
}
fn fade(at:f64,rate:f64,end:f64,duration:f64)->f64 {
    return if n.truthy(duration) {clamp((end-at/rate)/duration)} else {1f64};
}
record Lane {dry:List<f64>,mix:List<f64>,feed:List<f64>,room:List<f64>,echo:List<f64>,}
pub fn lane(rows:List<f64>,prior:List<f64>,feed:List<f64>,offset:f64,rate:f64,end:f64,duration:f64,session:Bool)->Lane {
    let indices=buffer_fill(quot_or(length(rows),2,0),0).freeze().map_indexed(fn(i)=>fn(x)=>i);
    let frames=buffer_fill(quot_or(length(rows),4,0),0).freeze().map_indexed(fn(i)=>fn(x)=>i);
    let dry=indices.map(fn(i)=>rows.at_or(i+(i&4294967294),0f64));
    let room=frames.map(fn(i)=>rows.at_or(i*4+2,0f64));
    let echo=frames.map(fn(i)=>rows.at_or(i*4+3,0f64));
    if session {
        let audio=dry.map_indexed(fn(i)=>fn(x)=>x*fade(offset+f64_from_u32(wrapping_shr(i,1)),rate,end,duration));
        return Lane{dry:audio,mix:[],feed:[],room:room,echo:echo};
    }
    let sum=dry.map_indexed(fn(i)=>fn(x)=>prior.at_or(i,0f64)+x);
    let send=dry.map_indexed(fn(i)=>fn(x)=>feed.at_or(i,0f64)+x*room.at_or(wrapping_shr(i,1),0f64));
    return Lane{dry:dry,mix:sum,feed:send,room:[],echo:[]};
}
record Print {mix:List<f64>,room:List<f64>,fades:List<f64>,}
pub fn finish(dry:List<f64>,room:List<f64>,at:f64,rate:f64,end:f64,duration:f64)->Print {
    let fades=dry.map_indexed(fn(i)=>fn(x)=>fade(at+f64_from_u32(wrapping_shr(i,1)),rate,end,duration));
    return Print{mix:dry.map_indexed(fn(i)=>fn(x)=>(x+room.at_or(i,0f64))*fades.at_or(i,1f64)),
        room:room.map_indexed(fn(i)=>fn(x)=>x*fades.at_or(i,1f64)),fades:fades};
}
pub fn fade_stem(dry:List<f64>,fades:List<f64>)->List<f64> {
    return dry.map_indexed(fn(i)=>fn(x)=>x*fades.at_or(i,1f64));
}
record Meters {peak:f64,clipped:f64,power:f64,}
pub fn meters(samples:List<f64>,prior:Meters)->Meters {
    var peak:f64=prior.peak;
    var clipped:f64=prior.clipped;
    var power:f64=prior.power;
    var left:f64=0f64;
    var i:u32=0;
    for x in samples {
        let p=m.max(m.abs(left),m.abs(x));
        let odd=(i&1)==1;
        peak=if odd {m.max(peak,p)} else {peak};
        clipped=if odd && p>1f64 {clipped+1f64} else {clipped};
        power=if odd {power+(left*left+x*x)} else {power};
        i=i+1;
        left=x;
    }
    return Meters{peak:peak,clipped:clipped,power:power};
}
pub fn rms(power:f64,count:f64)->f64 {return sqrt(power/(2f64*count));}

pub fn room(size:f64,decay:f64,gain:f64,damping:f64,rate:f64)->fx.Room {
    return fx.room(size,decay,gain,damping,rate);
}
// Each tap receives a view of its delayed block. Only the filter history
// crosses block boundaries. No full-track copies cross the value ABI.
record Tap {samples:u32,gain:f64,cross:Bool,pad:u32,values:List<f64>,}
record History {left:f64,right:f64,history:u32,}
record Wet {samples:List<f64>,state:History,}
fn sample(taps:List<Tap>,i:u32,age:u32)->fx.Pair {
    var l:f64=0f64;
    var r:f64=0f64;
    for tap in taps {
        let at=(i-tap.pad)*2;
        let a=if tap.cross {at+1} else {at};
        let b=if tap.cross {at} else {at+1};
        let gain=if tap.samples<=age {tap.gain} else {0f64};
        l=l+tap.values.at_or(a,0f64)*gain;
        r=r+tap.values.at_or(b,0f64)*gain;
    }
    return fx.Pair{left:l,right:r};
}
fn smooth(state:History,input:fx.Pair,pole:f64,cut:Bool)->History {
    if cut {return History{left:0f64,right:0f64,history:0};}
    return History{left:state.left+(input.left-state.left)*pole,right:state.right+(input.right-state.right)*pole,
        history:state.history+1};
}
pub fn wet(taps:List<Tap>,pole:f64,prior:History,cuts:List<Bool>)->Wet {
    var out:Buffer<f64>=Buffer.empty();
    var state:History=prior;
    var i:u32=0;
    for cut in cuts {
        let pair=sample(taps,i,state.history);
        state=smooth(state,pair,pole,cut);
        out=out.push(state.left).push(state.right);
        i=i+1;
    }
    return Wet{samples:out.freeze(),state:state};
}
record Played {time:f64,velocity:f64,gate:f64,}
record Group {before:List<Played>,after:List<Played>,}
record Difference {moved:u32,accented:u32,resized:u32,added:u32,dropped:u32,maxShiftSeconds:f64,}
fn shifts(group:Group)->List<Played> {
    let empty=Played{time:0f64,velocity:0f64,gate:0f64};
    let count=if length(group.before)<length(group.after) {length(group.before)} else {length(group.after)};
    return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(x)=>Played{
        time:m.abs(group.after.at_or(i,empty).time-group.before.at_or(i,empty).time),
        velocity:m.abs(group.after.at_or(i,empty).velocity-group.before.at_or(i,empty).velocity),
        gate:m.abs(group.after.at_or(i,empty).gate-group.before.at_or(i,empty).gate)});
}
pub fn groove(groups:List<Group>,before:u32,after:u32)->Difference {
    var moved:u32=0;
    var accented:u32=0;
    var resized:u32=0;
    var matched:u32=0;
    var maximum:f64=0f64;
    for group in groups {
        let rows=shifts(group);
        matched=matched+length(rows);
        moved=moved+length(rows.filter(fn(d)=>d.time>1e-8f64));
        accented=accented+length(rows.filter(fn(d)=>d.velocity>1e-8f64));
        resized=resized+length(rows.filter(fn(d)=>d.gate>1e-8f64));
        maximum=foldl(rows,maximum,fn(d)=>fn(old)=>m.max(old,d.time));
    }
    return Difference{moved:moved,accented:accented,resized:resized,added:after-matched,dropped:before-matched,maxShiftSeconds:maximum};
}
