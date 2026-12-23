module StudioGestureScore;
import "portagents_gesturemath.ink" as g;
import "portagents_contract.ink" as c;
import "js_math.ink" as m;
import "js_number.ink" as number;

pub fn id(name:String)->Bool {return c.identifier(name,false);}
pub fn integer(value:f64,lo:f64,hi:f64)->Bool {return c.integer(value,lo,hi);}
pub fn workspace()->List<f64> {return [0f64,0f64,0f64];}
fn indexAt(at:f64,size:f64)->u32 {
    let offset=if is_nan(at) {0f64} else {if at<0f64 {0f64-floor(0f64-at)} else {floor(at)}};
    let index=if offset<0f64 {m.max(size+offset,0f64)} else {m.min(offset,size)};
    return u32_from_f64(index).fold(fn(i)=>i,fn(u)=>0);
}
pub fn pack(length:f64,from:f64,to:f64)->List<u32> {
    let a=indexAt(from,length);
    let b=indexAt(to,length);
    if a>=b {return [];}
    return buffer_fill(b-a,0).freeze().map_indexed(fn(i)=>fn(unused)=>i+a);
}
record Limits {valid:Bool,step:f64,alpha:f64,}
pub fn limits(base:f64,lo:f64,hi:f64,speed:f64,acceleration:f64,rate:f64,limited:Bool,smooth:Bool)->Limits {
    let step=speed/rate;
    let alpha=if smooth&&limited {m.min(1f64,0.5f64*(acceleration/rate/speed))} else {1f64};
    return Limits{valid:base>=lo&&base<=hi&&(!limited||(speed>0f64&&step>0f64))&&
        (!smooth||(limited&&acceleration>0f64)),step:step,alpha:alpha};
}
record Envelope {start:f64,end:f64,leadIn:f64,release:f64,priority:f64,weight:f64,blend:String,curve:String,}
record Interval {first:f64,last:f64,valid:Bool,}
pub fn interval(row:Envelope,rate:f64)->Interval {
    let last=row.end+row.release;
    let first=m.max(0f64,row.start-row.leadIn);
    let valid=row.start>=0f64&&row.end>row.start&&row.leadIn>=0f64&&row.release>=0f64&&
        (row.leadIn==0f64||row.start-row.leadIn<row.start)&&(row.release==0f64||last>row.end)&&
        last<=1000000000000f64/rate&&integer(row.priority,-1024f64,1024f64)&&row.weight>=0f64&&row.weight<=1f64&&
        (row.blend=="replace"||row.blend=="add")&&(row.curve=="smooth"||row.curve=="linear");
    return Interval{first:first,last:last,valid:valid};
}
record Item {id:String,priority:f64,first:f64,last:f64,}
record Window {time:f64,active:List<u32>,}
record Schedule {rows:List<Window>,overlap:u32,}
fn precedes(a:Item,b:Item)->Bool {
    if a.priority!=b.priority {return a.priority<b.priority;}
    let n=string_byte_len(a.id);
    let k=string_byte_len(b.id);
    let size=if n<k {n} else {k};
    let zero:u32=0;
    let i=repeat_until(size,zero,fn(i)=>i<size&&string_byte_at(a.id,i).fold(fn(v)=>v,fn(u)=>0)!=string_byte_at(b.id,i).fold(fn(v)=>v,fn(u)=>0),fn(j)=>fn(i)=>i+1);
    if i==size {return n<k;}
    return string_byte_at(a.id,i).fold(fn(v)=>v,fn(u)=>0)<string_byte_at(b.id,i).fold(fn(v)=>v,fn(u)=>0);
}
fn item(rows:List<Item>,i:u32)->Item {return rows.at_or(i,Item{id:"",priority:0f64,first:0f64,last:0f64});}
fn insert(rows:List<Item>,active:List<u32>,i:u32)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    var added:Bool=false;
    let row=item(rows,i);
    for j in active {
        if !added&&precedes(row,item(rows,j)) {out=out.push(i);added=true;}
        out=out.push(j);
    }
    if !added {out=out.push(i);}
    return out.freeze();
}
// Start/end times are nonnegative. Sorting their bit patterns preserves
// chronological order. Expire active rows before adding simultaneous starts.
pub fn windows(items:List<Item>)->Schedule {
    var starts:Map<u64,List<u32>>=Map.empty();
    var dates:Buffer<u64>=Buffer.empty();
    var index:u32=0;
    for row in items {
        let stamp=f64_bits(row.first);
        let current=starts.get_or(stamp,[]).concat([index]);
        starts=starts.set(stamp,current);
        dates=dates.push(stamp).push(f64_bits(row.last));
        index=index+1;
    }
    var rows:Buffer<Window>=Buffer.empty();
    var active:List<u32>=[];
    var overlap:u32=0;
    var previous:f64=-1f64;
    for stamp in dates.freeze().sort() {
        let time=f64_from_bits(stamp);
        if previous!=time&&overlap<=64 {
            active=active.filter(fn(i)=>item(items,i).last>time);
            for i in starts.get_or(stamp,[]) {
                if length(active)<=64 {active=insert(items,active,i);}
            }
            if length(active)>overlap {overlap=length(active);}
            rows=rows.push(Window{time:time,active:active});
            previous=time;
        }
    }
    return Schedule{rows:rows.freeze(),overlap:overlap};
}
record Search {lo:u32,hi:u32,}
fn split(times:List<f64>,time:f64,s:Search)->Search {
    let mid=wrapping_shr(s.lo+s.hi,1);
    if times.at_or(mid,0f64)<=time {return Search{lo:mid+1,hi:s.hi};}
    return Search{lo:s.lo,hi:mid};
}
pub fn upper(times:List<f64>,time:f64)->u32 {
    return repeat_until(32,Search{lo:0,hi:length(times)},fn(s)=>s.lo>=s.hi,fn(i)=>fn(s)=>split(times,time,s)).lo;
}
record Tape {times:List<f64>,values:List<f64>,linear:Bool,}
pub fn validTape(t:Tape)->String {
    var previous:f64=-1f64;
    for time in t.times {
        if time<=previous {previous=2f64;} else {previous=time;}
    }
    if previous>1f64 {return "order";}
    var total:f64=0f64;
    var i:u32=0;
    for time in t.times {
        if i>0 {
            let span=time-t.times.at_or(i-1,0f64);
            let a=t.values.at_or(i-1,0f64);
            let b=t.values.at_or(i,0f64);
            let value=if t.linear {a+(b-a)*(0.5f64*span/span)} else {a};
            total=total+span*value;
        }
        i=i+1;
    }
    return if is_finite(total) {""} else {"overflow"};
}
pub fn read(t:Tape,time:f64)->f64 {
    let bound=upper(t.times,time);
    if bound==0 {return t.values.at_or(0,0f64);}
    let a=t.values.at_or(bound-1,0f64);
    if !t.linear||bound>=length(t.times) {return a;}
    let start=t.times.at_or(bound-1,0f64);
    let end=t.times.at_or(bound,0f64);
    return a+(t.values.at_or(bound,0f64)-a)*((time-start)/(end-start));
}
record Gain {weight:f64,phase:String,u:f64,}
pub fn envelope(row:Envelope,time:f64)->Gain {
    let fraction=if time<row.start {1f64-(row.start-time)/row.leadIn} else {
        if time>=row.end {1f64-(time-row.end)/row.release} else {1f64}};
    let phase=g.clamp(fraction,0f64,1f64);
    return Gain{weight:row.weight*(if row.curve=="linear" {phase} else {g.smooth(phase)}),
        phase:if time<row.start {"lead-in"} else {if time>=row.end {"release"} else {"hold"}},
        u:g.clamp((time-row.start)/(row.end-row.start),0f64,1f64)};
}
record Blend {value:f64,mean:f64,offset:f64,total:f64,priority:f64,}
pub fn start(value:f64)->Blend {return Blend{value:value,mean:0f64,offset:0f64,total:0f64,priority:-1025f64};}
pub fn apply(s:Blend)->f64 {return g.mix(s.value,s.mean,m.min(1f64,s.total))+s.offset;}
pub fn enter(state:Blend,priority:f64)->Blend {
    if state.priority==priority {return state;}
    let value=if state.priority< -1024f64 {state.value} else {apply(state)};
    return Blend{value:value,mean:0f64,offset:0f64,total:0f64,priority:priority};
}
pub fn blend(state:Blend,row:Envelope,gain:f64,target:f64)->Blend {
    let s=enter(state,row.priority);
    if gain==0f64 {return s;}
    if row.blend=="add" {
        return Blend{value:s.value,mean:s.mean,offset:s.offset+target*gain,total:s.total,priority:s.priority};
    }
    let total=s.total+gain;
    return Blend{value:s.value,mean:g.mix(s.mean,target,gain/total),offset:s.offset,total:total,priority:s.priority};
}

record LimitsAxis {lo:f64,hi:f64,step:f64,alpha:f64,base:f64,speed:f64,}
record Target {row:Envelope,tape:Tape,}
record Axis {limits:LimitsAxis,times:List<f64>,active:List<List<u32>>,items:List<Target>,}
record Motion {position:f64,waypoint:f64,velocity:f64,}
record Progress {motion:Motion,failed:f64,error:String,}
record Advance {state:List<Motion>,axis:u32,error:String,}
fn emptyTarget()->Target {
    let row=Envelope{start:0f64,end:1f64,leadIn:0f64,release:0f64,priority:0f64,weight:0f64,blend:"",curve:""};
    return Target{row:row,tape:Tape{times:[],values:[],linear:false}};
}
fn evaluate(axis:Axis,time:f64)->f64 {
    let index=upper(axis.times,time);
    if index==0 {return axis.limits.base;}
    let rows=axis.active.at_or(index-1,[]);
    if length(rows)==0 {return axis.limits.base;}
    var s:Blend=start(axis.limits.base);
    for i in rows {
        let target=axis.items.at_or(i,emptyTarget());
        let gain=envelope(target.row,time);
        let value=if gain.weight==0f64 {0f64} else {read(target.tape,gain.u)};
        s=blend(s,target.row,gain.weight,value);
    }
    return apply(s);
}
pub fn bound(value:f64,lo:f64,hi:f64)->f64 {return g.clamp(value,lo,hi);}
fn step(axis:Axis,previous:Motion,tick:f64,rate:f64)->Progress {
    let limits=axis.limits;
    let raw=evaluate(axis,tick/rate);
    let target=bound(raw,limits.lo,limits.hi);
    let waypoint=bound(g.slew(previous.waypoint,target,limits.step),limits.lo,limits.hi);
    let position=bound(g.mix(previous.position,waypoint,limits.alpha),limits.lo,limits.hi);
    let velocity=(position-previous.position)*rate;
    let valid=is_finite(waypoint)&&is_finite(position)&&is_finite(velocity);
    let error=if !is_finite(raw) {"mix"} else {if !valid {"motion"} else {""}};
    return Progress{motion:Motion{position:position,waypoint:waypoint,velocity:velocity},failed:tick,error:error};
}
fn advanceAxis(axis:Axis,initial:Motion,first:f64,steps:u32,rate:f64)->Progress {
    let init=Progress{motion:initial,failed:0f64,error:""};
    return repeat_until(steps,init,fn(p)=>p.error!="",fn(i)=>fn(p)=>step(axis,p.motion,first+f64_from_u32(i),rate));
}
// Run each independent axis to completion before publishing any positions.
// When several fail, report the earliest tick in score traversal order.
pub fn advance(axes:List<Axis>,state:List<Motion>,tick:f64,end:f64,rate:f64)->Advance {
    let steps=u32_from_f64(end-tick).fold(fn(n)=>n,fn(u)=>0);
    var out:Buffer<Motion>=Buffer.empty();
    var error:String="";
    var failed:f64=end+1f64;
    var index:u32=0;
    var i:u32=0;
    for axis in axes {
        let initial=state.at_or(i,Motion{position:0f64,waypoint:0f64,velocity:0f64});
        let result=advanceAxis(axis,initial,tick+1f64,steps,rate);
        if result.error!=""&&result.failed<failed {
            failed=result.failed;
            error=result.error;
            index=i;
        }
        out=out.push(result.motion);
        i=i+1;
    }
    return Advance{state:out.freeze(),axis:index,error:error};
}
pub fn checkpoint(a:LimitsAxis,state:Motion,tick:f64,rate:f64)->Bool {
    let p=state.position;
    let q=state.waypoint;
    let v=state.velocity;
    if tick==0f64 {return p==a.base&&q==p&&v==0f64;}
    let scale=m.max(m.abs(p),m.max(m.abs(q),a.step));
    let tolerance=1.7763568394002505e-15f64*scale;
    return p==bound(p,a.lo,a.hi)&&q==bound(q,a.lo,a.hi)&&m.abs(v)<=a.speed+tolerance*rate&&
        g.same((1f64-a.alpha)*(v/rate),a.alpha*q-a.alpha*p,tolerance);
}
pub fn flags(target:f64,request:f64,limited:Bool,alpha:f64,p:f64,q:f64)->List<String> {
    var result:Buffer<String>=Buffer.empty();
    if target!=request {result=result.push("range");}
    if limited&&q!=target {result=result.push("speed");}
    if limited&&alpha<1f64&&p!=q {result=result.push("acceleration");}
    return result.freeze();
}
pub fn seconds(index:f64,rate:f64)->f64 {return index/rate;}
pub fn budget(end:f64,tick:f64,work:f64)->Bool {return (end-tick)*work<=8000000f64;}
pub fn trace(from:f64,to:f64,every:f64,sampleWork:f64)->List<f64> {
    let size=1f64-floor((from-to)/every);
    if size>4096f64||size*sampleWork>200000f64 {return [];}
    let n=u32_from_f64(size).fold(fn(i)=>i,fn(u)=>0);
    return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>m.min(to,from+f64_from_u32(i)*every));
}
pub fn accounting(size:u32,overlap:u32,limited:Bool)->List<u32> {
    return [if limited {size} else {0},if limited {size*(1+overlap)} else {0},1+overlap];
}
pub fn packScalar(size:u32)->Bool {return size==1;}
pub fn tickAt(time:f64,rate:f64)->f64 {
    let at=time*rate;
    return g.rejoin(at,number.round(at));
}
