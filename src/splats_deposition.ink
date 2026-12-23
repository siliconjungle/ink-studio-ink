module StudioDeposition;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "js_number.ink" as n;

record Axis {min:f64,step:f64,count:f64,}
record Grid {x:Axis,y:Axis,z:Axis,depth:Bool,size:u32,minimum:f64,}
fn axis(lo:f64,hi:f64,count:f64)->Axis {return Axis{min:lo,step:(hi-lo)/count,count:count};}
pub fn grid(lo:r.Point,hi:r.Point,counts:r.Point,depth:Bool)->Grid {
    let x=axis(lo.x,hi.x,counts.x);
    let y=axis(lo.y,hi.y,counts.y);
    let z=axis(lo.z,hi.z,counts.z);
    return Grid{x:x,y:y,z:z,depth:depth,size:n.uint32(counts.x*counts.y*counts.z),minimum:r.max(x.step,r.max(y.step,z.step))/4f64};
}
record Deposit {at:r.Point,time:f64,duration:f64,}
pub fn stroke(a:r.Point,b:r.Point,start:f64,end:f64,interval:f64,sigma:f64,budget:f64)->List<Deposit> {
    let delta=m.sub(b,a);
    let span=end-start;
    let count=r.max(ceil(span/interval),ceil(m.len(delta)/sigma));
    if count>budget {return [];}
    let duration=span/count;
    return buffer_fill(n.uint32(count),0).freeze().map_indexed(fn(i)=>fn(k)=>interpolate(a,delta,start,span,duration,(f64_from_u32(i)+0.5f64)/count));
}
fn interpolate(a:r.Point,delta:r.Point,time:f64,span:f64,duration:f64,f:f64)->Deposit {
    return Deposit{at:m.mad(a,delta,f),time:time+f*span,duration:duration};
}
record Channel {index:u32,amount:f64,decay:f64,diffusion:f64,}
record Event {at:r.Point,time:f64,duration:f64,lifetime:f64,sigma:f64,writes:List<Channel>,}
pub fn retained(events:List<Event>,time:f64)->List<Bool> {return events.map(fn(e)=>e.time+e.lifetime>time);}
record Range {lo:f64,length:u32,}
fn extent(a:Axis,x:f64,s:f64)->Range {
    let lo=r.max(0f64,ceil((x-4f64*s-a.min)/a.step-0.5f64));
    let hi=r.min(a.count-1f64,floor((x+4f64*s-a.min)/a.step-0.5f64));
    return Range{lo:lo,length:n.uint32(r.max(0f64,hi-lo+1f64))};
}
fn center(a:Axis,i:f64)->f64 {return a.min+(i+0.5f64)*a.step;}
fn gaussian(delta:f64)->f64 {return math.exp(-0.5f64*delta*delta);}
fn kernel(a:Axis,x:f64,s:f64,range:Range)->List<f64> {
    return buffer_fill(range.length,0).freeze().map_indexed(fn(i)=>fn(k)=>gaussian((center(a,range.lo+f64_from_u32(i))-x)/s));
}
record Window {x:Range,y:Range,z:Range,sigma:f64,gain:f64,work:u32,}
fn window(g:Grid,e:Event,w:Channel,age:f64)->Window {
    let s=m.len(r.point(e.sigma,sqrt(2f64*w.diffusion*age),0f64));
    let exponent=if g.depth {3f64} else {2f64};
    let gain=e.duration*w.amount*math.exp(-w.decay*age)*math.pow(e.sigma/s,exponent);
    let x=extent(g.x,e.at.x,s);
    let y=extent(g.y,e.at.y,s);
    let z=if g.depth {extent(g.z,e.at.z,s)} else {Range{lo:0f64,length:1}};
    return Window{x:x,y:y,z:z,sigma:s,gain:gain,work:if m.abs(gain)<1e-35f64 {0} else {x.length*y.length*z.length}};
}
record Tile {x:List<f64>,y:List<f64>,z:List<f64>,base:u32,width:u32,stride:u32,gain:f64,}
fn add(t:Tile,i:u32,out:Buffer<f64>)->Buffer<f64> {
    let x=rem_or(i,length(t.x),0);
    let row=n.uint32(floor(f64_from_u32(i)/f64_from_u32(length(t.x))));
    let y=rem_or(row,length(t.y),0);
    let z=n.uint32(floor(f64_from_u32(row)/f64_from_u32(length(t.y))));
    let q=t.base+z*t.stride+y*t.width+x;
    let value=t.gain*t.z.at_or(z,0f64)*t.y.at_or(y,0f64)*t.x.at_or(x,0f64);
    let before=out.at_or(q,0f64);
    return out.set(q,math.fround(before+value));
}
fn deposit(g:Grid,e:Event,w:Window,id:u32,out:Buffer<f64>)->Buffer<f64> {
    let x=kernel(g.x,e.at.x,w.sigma,w.x);
    let y=kernel(g.y,e.at.y,w.sigma,w.y);
    let z=if g.depth {kernel(g.z,e.at.z,w.sigma,w.z)} else {[1f64]};
    let offset=w.x.lo+g.x.count*(w.y.lo+g.y.count*w.z.lo);
    let tile=Tile{x:x,y:y,z:z,base:id*g.size+n.uint32(offset),width:n.uint32(g.x.count),stride:n.uint32(g.x.count*g.y.count),gain:w.gain};
    return repeat_until(w.work,out,fn(a)=>false,fn(i)=>fn(a)=>add(tile,i,a));
}
record Frame {work:f64,values:List<f64>,}
pub fn capture(g:Grid,events:List<Event>,time:f64,channels:u32,budget:f64)->Frame {
    var out:Buffer<f64>=buffer_fill(g.size*channels,0f64);
    var work:f64=0f64;
    for e in events {
        let age=time-e.time;
        if age>=0f64&&time<e.time+e.lifetime {
            for c in e.writes {
                if c.amount!=0f64&&work<=budget {
                    let w=window(g,e,c,age);
                    work=work+f64_from_u32(w.work);
                    if w.work>0&&work<=budget {out=deposit(g,e,w,c.index,out);}
                }
            }
        }
    }
    return Frame{values:out.freeze(),work:work};
}
record AxisSample {lo:u32,hi:u32,t:f64,}
fn coordinate(a:Axis,x:f64)->AxisSample {
    let c=if a.step==0f64 {0f64} else {m.clamp((x-a.min)/a.step-0.5f64,0f64,a.count-1f64)};
    let lo=floor(c);
    return AxisSample{lo:n.uint32(lo),hi:n.uint32(r.min(lo+1f64,a.count-1f64)),t:c-lo};
}
fn row(values:List<f64>,q:u32,x:AxisSample)->f64 {
    return m.mix(values.at_or(q+x.lo,0f64),values.at_or(q+x.hi,0f64),x.t);
}
fn plane(values:List<f64>,x:AxisSample,y:AxisSample,z:u32,w:u32,h:u32)->f64 {
    let q=z*w*h;
    return m.mix(row(values,q+y.lo*w,x),row(values,q+y.hi*w,x),y.t);
}
pub fn read(g:Grid,values:List<f64>,p:r.Point)->f64 {
    let x=coordinate(g.x,p.x);
    let y=coordinate(g.y,p.y);
    let z=coordinate(g.z,p.z);
    let w=n.uint32(g.x.count);
    let h=n.uint32(g.y.count);
    let low=plane(values,x,y,z.lo,w,h);
    if z.t==0f64 {return low;}
    return m.mix(low,plane(values,x,y,z.hi,w,h),z.t);
}
record Distribution {total:f64,cumulative:List<f64>,threshold:f64,}
pub fn table(values:List<f64>,threshold:f64)->Distribution {
    var cumulative:Buffer<f64>=Buffer.empty();
    var total:f64=0f64;
    for x in values {
        total=total+r.max(0f64,x-threshold);
        cumulative=cumulative.push(total);
    }
    return Distribution{total:total,cumulative:cumulative.freeze(),threshold:threshold};
}
record Search {lo:u32,hi:u32,}
fn bisect(t:Distribution,s:Search,value:f64)->Search {
    let mid=wrapping_shr(s.lo+s.hi,1);
    return if t.cumulative.at_or(mid,0f64)>value {Search{lo:s.lo,hi:mid}} else {Search{lo:mid+1,hi:s.hi}};
}
record Pick {at:r.Point,index:u32,}
pub fn pick(g:Grid,t:Distribution,f:f64)->Pick {
    let value=r.min(f*t.total,t.total*(1f64-2.220446049250313e-16f64));
    let start=Search{lo:0,hi:g.size-1};
    let selected=repeat_until(24,start,fn(s)=>s.lo>=s.hi,fn(i)=>fn(s)=>bisect(t,s,value));
    let index=f64_from_u32(selected.lo);
    let x=center(g.x,n.remainder(index,g.x.count));
    let y=center(g.y,n.remainder(floor(index/g.x.count),g.y.count));
    let z=center(g.z,floor(index/(g.x.count*g.y.count)));
    return Pick{at:r.point(x,y,z),index:selected.lo};
}
