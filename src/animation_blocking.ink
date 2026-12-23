module StudioAnimationBlocking;
import "animation_raised.ink" as raised;
import "animation_events.ink" as events;

// Missing keys, scalar channels and vectors stay distinct until the
// channel width is known. Uniform scales can mix with XYZ scales.
record Value {kind:u32,values:List<f64>,}
record Channel {valid:Bool,vector:Bool,values:List<List<f64>>,}
record Mixed {valid:Bool,vector:Bool,values:List<f64>,}
record Marker {time:f64,pose:Bool,}
record Segment {id:u32,left:u32,right:u32,}
record Plan {valid:Bool,markers:List<Segment>,}
record Range {lo:u32,hi:u32,}

pub fn valid(channel:String,width:u32,vector:Bool)->Bool {
    if channel=="turn" {return vector&&width==9;}
    if channel=="pos"||channel=="rot" {return vector&&width==3;}
    if channel=="scale" {return !vector||width==3;}
    return width>0;
}
fn mirrored(channel:String,v:f64,i:u32)->f64 {
    if channel=="twist" {return -v;}
    if channel=="pos"&&i==0 {return -v;}
    if channel=="rot"&&i!=0 {return -v;}
    if channel=="turn"&&(i==1||i==2||i==3||i==6) {return -v;}
    return v;
}
pub fn mirror(channel:String,values:List<f64>)->List<f64> {
    return values.map_indexed(fn(i)=>fn(x)=>mirrored(channel,x,i));
}
fn neutral(channel:String,width:u32)->List<f64> {
    if channel=="turn" {return [1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64];}
    let fallback=if raised.multiplies(channel)||channel=="show" {1f64} else {0f64};
    return buffer_fill(width,fallback).freeze();
}
fn promote(input:Value,rest:List<f64>)->List<f64> {
    if input.kind==0 {return rest;}
    if input.kind==1&&length(rest)>1 {return buffer_fill(length(rest),input.values.at_or(0,0f64)).freeze();}
    return input.values;
}
fn channel_values(name:String,values:List<Value>)->Channel {
    var width:u32=0;
    var scalar:Bool=false;
    var consistent:Bool=true;
    for item in values {
        if item.kind==2 {
            if width!=0&&width!=length(item.values) {consistent=false;}
            width=length(item.values);
        }
        if item.kind==1 {scalar=true;}
    }
    let vector=width>0;
    let rest=neutral(name,if vector {width} else {1});
    let ok=consistent&&(!vector||!scalar||name=="scale");
    return Channel{valid:ok,vector:vector,values:values.map(fn(v)=>promote(v,rest))};
}
fn delta(angle:Bool,x:f64,y:f64)->f64 {
    return if angle {raised.short_angle(x,y)} else {y-x};
}
fn lerp(a:List<f64>,b:List<f64>,angle:Bool,w:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(x)=>x+delta(angle,x,b.at_or(i,0f64))*w);
}
pub fn between(name:String,from:Value,to:Value,weight:f64)->Mixed {
    let c=channel_values(name,[from,to]);
    let out=lerp(c.values.at_or(0,[]),c.values.at_or(1,[]),name=="rot",weight);
    return Mixed{valid:c.valid,vector:c.vector,values:out};
}
pub fn track(name:String,values:List<Value>)->Channel {
    let channel=channel_values(name,values);
    if name!="rot"||!channel.valid {return channel;}
    var out:Buffer<List<f64>>=Buffer.empty();
    var last:List<f64>=[];
    for row in channel.values {
        let next=if length(last)==0 {row} else {lerp(last,row,true,1f64)};
        out=out.push(next);
        last=next;
    }
    return Channel{..channel,values:out.freeze()};
}
fn following(sorted:List<Marker>)->List<u32> {
    let n=length(sorted);
    var right:u32=n;
    var neighbors:Buffer<u32>=buffer_fill(n,n);
    var k:u32=n;
    for entry in sorted {
        k=k-1;
        if sorted.at_or(k,Marker{time:0f64,pose:false}).pose {right=k;}
        neighbors=neighbors.set(k,right);
    }
    return neighbors.freeze();
}
pub fn plan(markers:List<Marker>)->Plan {
    let ids=events.order(markers.map(fn(row)=>row.time));
    let fallback=Marker{time:0f64,pose:false};
    let sorted=ids.map(fn(i)=>markers.at_or(i,fallback));
    let neighbors=following(sorted);
    let n=length(markers);
    var left:u32=n;
    var ok:Bool=true;
    var earlier:f64=-1f64;
    var out:Buffer<Segment>=Buffer.empty();
    for row in sorted {
        let i=out.len();
        if row.pose {left=i;}
        let next=neighbors.at_or(i,n);
        if left==n||next==n||earlier==row.time {ok=false;}
        earlier=row.time;
        out=out.push(Segment{id:ids.at_or(i,n),left:left,right:next});
    }
    return Plan{valid:ok,markers:out.freeze()};
}
pub fn times(raw:List<f64>)->List<f64> {
    var values:Buffer<f64>=Buffer.empty();
    var last:f64=0f64;
    for id in events.order(raw) {
        let x=raw.at_or(id,0f64);
        if values.len()==0||x!=last {values=values.push(x);}
        last=x;
    }
    return values.freeze();
}
fn narrow(times:List<f64>,t:f64,s:Range)->Range {
    let mid=s.lo+quot_or(s.hi-s.lo,2,0);
    return if times.at_or(mid,0f64)<=t {Range{..s,lo:mid+1}} else {Range{..s,hi:mid}};
}
pub fn held(times:List<f64>,t:f64)->f64 {
    let bounds=Range{lo:0,hi:length(times)};
    let found=repeat_until(32,bounds,fn(s)=>s.lo>=s.hi,fn(i)=>fn(s)=>narrow(times,t,s));
    return if found.lo==0 {0f64} else {times.at_or(found.lo-1,0f64)};
}
