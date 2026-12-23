module StudioSimulationEvents;
import "animation_timecode.ink" as t;
import "portagents_contract.ink" as c;

fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>i);}
fn zero()->t.Ratio {return t.Ratio{n:t.Integer{negative:false,digits:[]},d:t.Integer{negative:false,digits:[1]}};}
pub fn clock(period:t.Ratio,rate:f64,hasRate:Bool)->Bool {
    return t.compare(period,zero())>0f64&&(!hasRate||c.integer(rate,1f64,192000f64));
}
pub fn kind(timed:Bool,sampled:Bool,timecode:Bool,period:Bool,tick:f64)->u32 {
    if timed {return if sampled {1} else {2};}
    if timecode {return 3;}
    if period&&c.integer(tick,0f64,9007199254740991f64) {return 4;}
    return 5;
}
pub fn stamp(sample:t.Ratio,fraction:t.Ratio,rate:t.Ratio)->t.Ratio {return t.div(t.add(sample,fraction),rate);}
pub fn tickTime(tick:t.Ratio,period:t.Ratio)->t.Ratio {return t.mul(tick,period);}
pub fn valid(time:t.Ratio)->Bool {return !time.n.negative;}
pub fn window(start:t.Ratio,stop:t.Ratio)->Bool {return valid(start)&&t.compare(start,stop)<=0f64;}
pub fn select(times:List<t.Ratio>,start:t.Ratio,stop:t.Ratio)->List<u32> {
    var result:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for time in times {
        if t.compare(time,start)>=0f64&&t.compare(time,stop)<0f64 {result=result.push(i);}
        i=i+1;
    }
    return result.freeze();
}
fn merge(times:List<t.Ratio>,a:List<u32>,b:List<u32>)->List<u32> {
    var left:u32=0;
    var right:u32=0;
    var result:Buffer<u32>=Buffer.empty();
    for i in indices(length(a)+length(b)) {
        let x=a.at_or(left,0);
        let y=b.at_or(right,0);
        if right>=length(b)||(left<length(a)&&t.compare(times.at_or(x,zero()),times.at_or(y,zero()))<=0f64) {
            result=result.push(x);left=left+1;
        } else {
            result=result.push(y);right=right+1;
        }
    }
    return result.freeze();
}
fn combine(times:List<t.Ratio>,runs:List<List<u32>>)->List<List<u32>> {
    var out:Buffer<List<u32>>=Buffer.empty();
    for i in indices(quot_or(length(runs)+1,2,0)) {
        out=out.push(merge(times,runs.at_or(i*2,[]),runs.at_or(i*2+1,[])));
    }
    return out.freeze();
}
// The clock uses little-endian base-10000 digits. A safe integer is
// bounded by the four digits of 9007199254740991.
fn safe(x:t.Integer)->Bool {
    let d=x.digits;
    if length(d)!=4 {return length(d)<4;}
    let hi=d.at_or(3,0)*10000+d.at_or(2,0);
    let lo=d.at_or(1,0)*10000+d.at_or(0,0);
    return hi<90071992||(hi==90071992&&lo<=54740991);
}
record Address {index:u32,exact:Bool,whole:Bool,}
fn address(time:t.Ratio,i:u32)->Address {
    return Address{index:i,exact: !safe(time.n)|| !safe(time.d),whole:length(time.d.digits)==1&&time.d.digits.at_or(0,0)==1};
}
pub fn order(times:List<t.Ratio>)->List<Address> {
    let initial=indices(length(times)).map(fn(i)=>[i]);
    let sorted=repeat_until(32,initial,fn(runs)=>length(runs)<=1,fn(i)=>fn(runs)=>combine(times,runs));
    return sorted.at_or(0,[]).map(fn(i)=>address(times.at_or(i,zero()),i));
}
