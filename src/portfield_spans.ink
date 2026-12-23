module StudioPortfieldSpans;
import "portfield_wet_math.ink" as wet;
import "portfield_scheduler.ink" as s;
import "geometry_profile.ink" as g;
import "js_math.ink" as m;
import "js_number.ink" as js;
record Domain {min:List<f64>,max:List<f64>,nx:u32,nz:u32,dx:f64,dz:f64,}
record Box {min:List<f64>,max:List<f64>,}
fn at(p:List<f64>,i:u32)->f64 {return p.at_or(i,0f64);}
fn f(x:u32)->f64 {return f64_from_u32(x);}
pub fn domain(raw:Box,nx:u32,nz:u32)->Domain {
    let lo=raw.min.map(fn(x)=>m.fround(x));
    let hi=raw.max.map(fn(x)=>m.fround(x));
    let dx=m.fround((at(hi,0)-at(lo,0))/f(nx));
    let dz=m.fround((at(hi,2)-at(lo,2))/f(nz));
    return Domain{min:lo,max:hi,nx:nx,nz:nz,dx:dx,dz:dz};
}
pub fn center(c:Domain,x:f64,z:f64)->List<f64> {return wet.center(x,z,c.min,c.dx,c.dz);}
record Span {min:f64,max:f64,label:u32,}
record Column {spans:Buffer<Span>,count:u32,last:Span,}
fn push(q:Column,v:Span)->Column {
    if v.min>=v.max {return q;}
    if q.count>0 && q.last.label==v.label {
        let merged=Span{..q.last,max:v.max};
        return Column{..q,spans:q.spans.set(q.count-1,merged),last:merged};
    }
    return Column{spans:q.spans.push(v),count:q.count+1,last:v};
}
pub fn pack(raw:List<Span>,low:f64,high:f64)->List<Span> {
    var q:Column=Column{spans:Buffer.empty(),count:0,last:Span{min:low,max:low,label:0}};
    for v in raw {
        let air=Span{min:q.last.max,max:v.min,label:0};
        q=push(push(q,air),v);
    }
    let end=Span{min:q.last.max,max:high,label:0};
    let result=push(q,end);
    return result.spans.freeze();
}
pub fn steps(c:Domain,step:f64,count:f64,budget:f64)->f64 {
    let n=ceil((at(c.max,1)-at(c.min,1))/step);
    return if f(c.nx)*f(c.nz)*(n+1f64)*count>budget {0f64} else {n};
}
pub fn height(lo:f64,hi:f64,i:f64,steps:f64)->f64 {return if i==steps {hi} else {lo+i*(hi-lo)/steps};}
record Interval {a:f64,b:f64,mid:f64,}
pub fn interval(a:f64,b:f64)->Interval {return Interval{a:a,b:b,mid:(a+b)/2f64};}
pub fn refine(q:Interval,same:Bool)->Interval {
    return if same {interval(q.a,q.mid)} else {interval(q.mid,q.b)};
}
pub fn rounded(y:f64)->f64 {return m.fround(y);}
record Event {y:f64,i:u32,state:Bool,}
record Segment {min:f64,max:f64,mid:f64,id:u32,}
fn event(events:List<Event>,i:u32)->Event {return events.at_or(i,Event{y:0f64,i:0,state:false});}
fn sequence(events:List<Event>)->List<Event> {
    let byId=s.order(events.map_indexed(fn(i)=>fn(e)=>s.Request{id:i,priority:0f64-f(e.i)}));
    let byHeight=s.order(byId.map_indexed(fn(i)=>fn(k)=>s.Request{id:i,priority:0f64-event(events,k.id).y}));
    return byHeight.map(fn(k)=>event(events,byId.at_or(k.id,s.blank()).id));
}
pub fn segments(events:List<Event>,inside:List<Bool>,lo:f64,hi:f64)->List<Segment> {
    let sorted=sequence(events);
    var spans:Buffer<Segment>=Buffer.empty();
    var last:f64=lo;
    var current:Buffer<Bool>=Buffer.empty();
    for state in inside {current=current.push(state);}
    for j in g.indices(length(events)+1) {
        let e=sorted.at_or(j,Event{y:hi,i:0,state:false});
        if e.y>last {
            var id:u32=length(inside);
            for i in g.indices(length(inside)) {
                if id==length(inside) && current.at_or(i,false) {id=i;}
            }
            if id<length(inside) {spans=spans.push(Segment{min:last,max:e.y,mid:(last+e.y)/2f64,id:id});}
        }
        current=current.set(e.i,e.state);
        last=e.y;
    }
    return spans.freeze();
}
fn same(a:List<f64>,b:List<f64>)->Bool {
    return length(a)==length(b) && foldl(g.indices(length(a)),true,fn(i)=>fn(q)=>q && at(a,i)==at(b,i));
}
fn aligned(a:f64,b:f64,size:f64)->Bool {return m.abs(a-b)<=size*1e-5f64;}
fn overlap(c:Domain,b:Box)->Bool {
    return foldl(g.indices(3),true,fn(i)=>fn(q)=>q && at(c.min,i)<=at(b.max,i) && at(c.max,i)>=at(b.min,i));
}
pub fn sameDomain(a:Domain,b:Domain)->Bool {
    return a.nx==b.nx && a.nz==b.nz && same(a.min,b.min) && same(a.max,b.max);
}
pub fn reuse(a:Domain,b:Domain,dirty:List<Box>)->Bool {
    return sameDomain(a,b) && foldl(dirty,true,fn(box)=>fn(q)=>q && !overlap(a,box));
}
record Data {offsets:List<f64>,heights:List<f64>,labels:List<f64>,palette:List<f64>,}
pub fn equal(a:Data,b:Data)->Bool {
    return same(a.offsets,b.offsets) && same(a.heights,b.heights) && same(a.labels,b.labels) && same(a.palette,b.palette);
}
fn offset(tiles:List<Domain>,axis:u32,size:f64)->f64 {
    let start=foldl(tiles,1e6f64,fn(c)=>fn(x)=>m.min(x,at(c.min,axis)));
    let d=start-floor(start/size)*size;
    return if m.min(d,size-d)<size*1e-6f64 {0f64} else {d};
}
record Entry {x0:f64,z0:f64,nx:u32,nz:u32,error:u32,}
fn axis(c:Domain,i:u32,start:f64,size:f64,count:u32)->f64 {
    let x=at(c.min,i);
    let index=js.round((x-start)/size);
    if m.abs(index)>9007199254740991f64 || !aligned(start+index*size,x,size) || !aligned(x+f(count)*size,at(c.max,i),size) {return 1e16f64;}
    return index;
}
fn entry(c:Domain,phase:List<f64>,dx:f64,dz:f64)->Entry {
    let x=axis(c,0,at(phase,0),dx,c.nx);
    let z=axis(c,2,at(phase,1),dz,c.nz);
    let err:u32=if aligned(c.dx,dx,dx) && aligned(c.dz,dz,dz) {0} else {2};
    return Entry{x0:x,z0:z,nx:c.nx,nz:c.nz,error:if x==1e16f64 || z==1e16f64 {1} else {err}};
}
record Layout {phase:List<f64>,entries:List<Entry>,}
pub fn layout(tiles:List<Domain>,origin:List<f64>,dx:f64,dz:f64)->Layout {
    let phase=if length(origin)>0 {origin} else {[offset(tiles,0,dx),offset(tiles,2,dz)]};
    return Layout{phase:phase,entries:tiles.map(fn(c)=>entry(c,phase,dx,dz))};
}
