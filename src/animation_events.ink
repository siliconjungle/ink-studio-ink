module StudioAnimationEvents;
import "js_math.ink" as math;
import "js_number.ink" as number;

// A row points back into the caller's payload table. Payload objects can
// therefore keep their identity across seeks, reverse playback and repeats.
record Entry {index:u32,at:f64,}
record Lane {rows:List<Entry>,span:f64,repeat:Bool,rate:f64,reverse:Bool,}
record Emission {index:u32,time:f64,cycle:f64,}
record Window {cycles:Bool,overflow:Bool,events:List<Emission>,}

pub fn budget()->u32 {return 10000;}
pub fn valid_name(count:u32,visible:Bool,reserved:Bool)->Bool {return count<=128&&visible&&!reserved;}
pub fn response_size(count:u32)->Bool {return count>0&&count<=32;}
pub fn gain(value:f64)->Bool {return is_finite(value)&&value>=0f64;}
pub fn channel(value:f64)->Bool {return gain(value)&&value<=255f64;}
pub fn accepts_effect(name:String)->Bool {return name!="sound"&&name!="freeze"&&name!="slow";}
pub fn active(start:f64,duration:f64,end:f64)->Bool {return start+duration>end;}
pub fn legal(time:f64,duration:f64)->Bool {
    return is_finite(time)&&time>=0f64&&time<=duration;
}
fn close(a:f64,b:f64)->Bool {
    if a==b {return true;}
    if !is_finite(a)||!is_finite(b) {return false;}
    let scale=math.max(1f64,math.max(math.abs(a),math.abs(b)));
    return math.abs(a-b)<=1.7763568394002505e-15f64*scale;
}
pub fn due(time:f64,now:f64)->Bool {return time<=now||close(time,now);}
record Cursor {valid:Bool,dt:f64,next:f64,}
pub fn cursor(previous:f64,time:f64)->Cursor {
    return Cursor{valid:due(previous,time),dt:math.max(0f64,time-previous),next:math.max(previous,time)};
}
fn empty()->Entry {return Entry{index:0,at:0f64};}
fn smaller(x:u32,y:u32)->u32 {return if x<y {x} else {y};}

// Stable, iterative merge. Keep simultaneous cues in declaration order even
// when the source runs backwards. The event budget bounds the scratch list.
fn merge(input:List<Entry>,width:u32)->List<Entry> {
    let count=length(input);
    var out:Buffer<Entry>=Buffer.empty();
    var left:u32=0;
    var center:u32=0;
    var right:u32=0;
    var stop:u32=0;
    var i:u32=0;
    for entry in input {
        if i==stop {
            left=i;
            center=smaller(i+width,count);
            right=center;
            stop=smaller(center+width,count);
        }
        let a=input.at_or(left,empty());
        let b=input.at_or(right,empty());
        if left<center&&(right==stop||a.at<=b.at) {
            out=out.push(a);
            left=left+1;
        } else {
            out=out.push(b);
            right=right+1;
        }
        i=i+1;
    }
    return out.freeze();
}
fn ordered(input:List<Entry>)->List<Entry> {
    var items:List<Entry>=input;
    var width:u32=1;
    for i in 0..31 {
        if width<length(input) {
            items=merge(items,width);
            width=width+width;
        }
    }
    return items;
}
pub fn order(times:List<f64>)->List<u32> {
    let items=times.map_indexed(fn(i)=>fn(t)=>Entry{index:i,at:t});
    return ordered(items).map(fn(row)=>row.index);
}
pub fn track(times:List<f64>,duration:f64,speed:f64,loop:Bool)->Lane {
    let rate=math.abs(speed);
    let span=if rate==0f64 {math.infinity()} else {duration/rate};
    let reverse=speed<0f64;
    var rows:Buffer<Entry>=Buffer.empty();
    var index:u32=0;
    for time in times {
        let offset=if reverse {duration-time} else {time};
        if rate!=0f64||offset==0f64 {
            let at=if rate==0f64 {0f64} else {offset/rate};
            rows=rows.push(Entry{index:index,at:at});
        }
        index=index+1;
    }
    return Lane{rows:ordered(rows.freeze()),span:span,repeat:rate>0f64&&loop,rate:rate,reverse:reverse};
}
pub fn event_time(at:f64,span:f64,cycle:f64)->f64 {
    return (if cycle==0f64 {0f64} else {cycle*span})+at;
}
pub fn sample(age:f64,duration:f64,span:f64,rate:f64,reverse:Bool,loop:Bool)->f64 {
    let clock=if loop {number.remainder(age,span)} else {math.min(age,span)};
    let boundary=loop&&age>=span&&(close(age,age-clock)||close(age,age+span-clock));
    let t=math.min(duration,(if boundary {0f64} else {clock})*rate);
    return if reverse {duration-t} else {t};
}
fn collect(lane:Lane,from:f64,to:f64,cycle:f64,events:Buffer<Emission>)->Buffer<Emission> {
    var out:Buffer<Emission>=events;
    for row in lane.rows {
        let time=event_time(row.at,lane.span,cycle);
        if !due(time,from)&&due(time,to)&&out.len()<=budget() {
            out=out.push(Emission{index:row.index,time:math.min(time,to),cycle:cycle});
        }
    }
    return out;
}
pub fn between(lane:Lane,from:f64,to:f64)->Window {
    if length(lane.rows)==0||to<0f64 {return Window{cycles:false,overflow:false,events:[]};}
    let first=if lane.repeat {math.max(0f64,floor(from/lane.span)-1f64)} else {0f64};
    let last=if lane.repeat {floor(to/lane.span)+1f64} else {0f64};
    if !is_finite(last)||last>9007199254740991f64||last-first>f64_from_u32(budget()) {
        return Window{cycles:true,overflow:false,events:[]};
    }
    let count=u32_from_f64(last-first+1f64).fold(fn(n)=>n,fn(unit)=>0);
    let start:Buffer<Emission>=Buffer.empty();
    let emitted=repeat_until(count,start,fn(out)=>out.len()>budget(),
        fn(i)=>fn(out)=>collect(lane,from,to,first+f64_from_u32(i),out));
    if emitted.len()>budget() {return Window{cycles:false,overflow:true,events:[]};}
    return Window{cycles:false,overflow:false,events:emitted.freeze()};
}
