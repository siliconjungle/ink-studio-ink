module StudioPortfieldTrack;
import "js_math.ink" as m;
import "portfield_draw.ink" as d;

record P {x:f64,y:f64,}
record Frame {time:f64,confidence:f64,x:f64,y:f64,box:Bool,left:f64,top:f64,w:f64,h:f64,rings:List<List<P>>,}
record Anchor {mode:u32,u:f64,v:f64,threshold:f64,hold:f64,smooth:f64,lag:f64,dx:f64,dy:f64,}
record State {time:f64,seen:Bool,lost:Bool,observed:f64,missing:f64,confidence:f64,x:f64,y:f64,}
record Reading {valid:Bool,x:f64,y:f64,}
fn measurement(f:Frame,a:Anchor)->Reading {
    let none=Reading{valid:false,x:0f64,y:0f64};
    if f.confidence<a.threshold {return none;}
    if a.mode==0 {return Reading{valid:true,x:f.x,y:f.y};}
    if a.mode==1 {return Reading{valid:f.box,x:f.left+f.w*a.u,y:f.top+f.h*a.v};}
    let r=m.hypot(a.u,a.v);
    let u=a.u/r;
    let v=a.v/r;
    var far:f64= -1f64;
    for ring in f.rings {
        var i:u32=0;
        for p in ring {
            i=i+1;
            let q=ring.at_or(if i==length(ring) {0} else {i},p);
            far=m.max(far,d.ray(f.x,f.y,u,v,p.x,p.y,q.x,q.y));
        }
    }
    return Reading{valid:far>=0f64,x:f.x+u*far,y:f.y+v*far};
}
fn blank()->State {
    return State{time:0f64,seen:false,lost:false,observed:0f64,missing:0f64,confidence:0f64,x:0f64,y:0f64};
}
fn next(f:Frame,a:Anchor,last:State)->State {
    let p=measurement(f,a);
    if !p.valid {
        return State{..last,time:f.time,lost:last.seen,missing:if last.lost {last.missing} else {f.time}};
    }
    let blend=last.seen && (!last.lost || f.time+1e-9f64<last.missing+a.hold) && a.smooth>0f64;
    let t=if blend {d.smooth(f.time,last.observed,a.smooth)} else {1f64};
    return State{time:f.time,seen:true,lost:false,observed:f.time,missing:0f64,confidence:f.confidence,
        x:if t==1f64 {p.x} else {last.x+(p.x-last.x)*t},
        y:if t==1f64 {p.y} else {last.y+(p.y-last.y)*t}};
}
pub fn trace(frames:List<Frame>,a:Anchor)->List<State> {
    var out:Buffer<State>=Buffer.empty();
    var last:State=blank();
    for f in frames {
        last=next(f,a,last);
        out=out.push(last);
    }
    return out.freeze();
}
record Range {lo:u32,hi:u32,}
fn seek(rows:List<State>,t:f64,s:Range)->Range {
    let mid=quot_or(s.lo+s.hi,2,0);
    if rows.at_or(mid,blank()).time<=t+1e-9f64 {return Range{..s,lo:mid+1};}
    return Range{..s,hi:mid};
}
pub fn sample(rows:List<State>,a:Anchor,time:f64)->State {
    let t=time-a.lag;
    let index=repeat_until(15,Range{lo:0,hi:length(rows)},fn(s)=>s.lo>=s.hi,fn(i)=>fn(s)=>seek(rows,t,s)).lo;
    if index==0 {return blank();}
    let current=rows.at_or(index-1,blank());
    if !current.seen || (current.lost && t+1e-9f64>=current.missing+a.hold) {
        return State{..current,seen:false};
    }
    let right=rows.at_or(index,blank());
    let k=if !current.lost && right.seen && !right.lost {d.weight(t,current.time,right.time)} else {0f64};
    return State{..current,x:d.interpolate(current.x,a.dx,right.x,k),y:d.interpolate(current.y,a.dy,right.y,k)};
}
