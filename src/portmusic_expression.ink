module StudioMusicExpression;
import "js_math.ink" as m;

pub fn valid_point(t:f64,value:f64,prior:f64,low:f64,high:f64)->Bool {
    return t>=0f64 && t<=1f64 && t>prior && value>=low && value<=high;
}
record Point {t:f64,x:f64,}
record Segment {t:f64,x:f64,area:f64,slope:f64,}
record Curve {parts:List<Segment>,peak:f64,exponential:Bool,}
fn first()->Point {return Point{t:0f64,x:0f64};}
fn empty()->Segment {return Segment{t:0f64,x:0f64,area:0f64,slope:0f64};}
fn convert(x:f64,kind:u32,rate:f64)->f64 {
    if kind==1 {return m.pow(2f64,x/1200f64);}
    if kind==2 {return m.log(m.min(x,rate*0.47f64));}
    return x;
}
pub fn curve(raw:List<Point>,gate:f64,kind:u32,rate:f64)->Curve {
    let points=raw.map(fn(p)=>Point{t:p.t*gate,x:convert(p.x,kind,rate)});
    var prior:Point=points.at_or(0,first());
    var area:f64=0f64;
    var peak:f64=prior.x;
    var parts:Buffer<Segment>=Buffer.empty();
    if prior.t>0f64 {
        prior=Point{t:0f64,x:prior.x};
        parts=parts.push(Segment{t:0f64,x:prior.x,area:0f64,slope:0f64});
    }
    for p in points {
        area=area+(p.t-prior.t)*(p.x+prior.x)/2f64;
        parts=parts.push(Segment{t:p.t,x:p.x,area:area,slope:0f64});
        peak=m.max(peak,p.x);
        prior=p;
    }
    return Curve{parts:parts.freeze(),peak:peak,exponential:false};
}
fn measure(row:Segment,dt:f64)->f64 {
    return row.x*(if m.abs(row.slope)<1e-12f64 {dt} else {m.expm1(row.slope*dt)/row.slope});
}
record Range {lo:u32,hi:u32,}
fn narrow(rows:List<Segment>,t:f64,r:Range)->Range {
    let mid=wrapping_shr(r.lo+r.hi,1);
    return if rows.at_or(mid,empty()).t<=t {Range{lo:mid,hi:r.hi}} else {Range{lo:r.lo,hi:mid}};
}
pub fn sample(c:Curve,time:f64,offset:f64,integral:Bool)->f64 {
    let t=time+offset;
    let rows=c.parts;
    let pos=repeat_until(32,Range{lo:0,hi:length(rows)},fn(r)=>r.hi<=r.lo+1,fn(i)=>fn(r)=>narrow(rows,t,r));
    let row=rows.at_or(pos.lo,empty());
    let dt=m.max(0f64,t-row.t);
    if c.exponential {
        return if integral {row.area+measure(row,dt)} else {row.x*m.exp(row.slope*dt)};
    }
    let next=rows.at_or(pos.hi,row);
    let x=if pos.hi<length(rows) {row.x+(next.x-row.x)*dt/(next.t-row.t)} else {row.x};
    return if integral {row.area+dt*(row.x+x)/2f64} else {x};
}
// The two pitch lanes add in cents. Split at both saturation crossings before
// integrating each exponential segment, preserving phase through a splice.
fn crossing(out:Buffer<Point>,a:Point,b:Point,bound:f64)->Buffer<Point> {
    if bound>m.min(a.x,b.x) && bound<m.max(a.x,b.x) {
        return out.push(Point{t:a.t+(b.t-a.t)*(bound-a.x)/(b.x-a.x),x:bound});
    }
    return out;
}
fn clipped(times:List<f64>,base:Curve,other:Curve,offset:f64)->List<Point> {
    var out:Buffer<Point>=Buffer.empty();
    var prev:Point=first();
    var started:Bool=false;
    for t in times {
        let x=sample(base,t,0f64,false)+sample(other,t,offset,false);
        let p=Point{t:t,x:x};
        if started {
            let bound=if x<prev.x {1200f64} else {-1200f64};
            out=crossing(out,prev,p,bound);
            out=crossing(out,prev,p,-bound);
        }
        out=out.push(Point{t:t,x:m.max(-1200f64,m.min(1200f64,x))});
        prev=p;
        started=true;
    }
    return out.freeze();
}
pub fn performed(times:List<f64>,base:Curve,other:Curve,offset:f64)->Curve {
    let points=clipped(times,base,other,offset);
    var parts:Buffer<Segment>=Buffer.empty();
    var i:u32=0;
    var total:f64=0f64;
    var peak:f64=0f64;
    for p in points {
        let next=points.at_or(i+1,p);
        let slope=if i+1<length(points) {0.6931471805599453f64/1200f64*(next.x-p.x)/(next.t-p.t)} else {0f64};
        let ratio=m.pow(2f64,p.x/1200f64);
        let row=Segment{t:p.t,x:ratio,area:total,slope:slope};
        parts=parts.push(row);
        peak=m.max(peak,ratio);
        if i+1<length(points) {total=total+measure(row,next.t-p.t);}
        i=i+1;
    }
    return Curve{parts:parts.freeze(),peak:peak,exponential:true};
}
pub fn gain(a:f64,b:f64,db:f64,other_db:f64)->f64 {return a*b*m.pow(10f64,(db+other_db)/20f64);}
pub fn cutoff(value:f64,rate:f64)->f64 {return 1f64-m.exp(-6.283185307179586f64*m.exp(value)/rate);}
pub fn shifted(times:List<f64>,offset:f64)->List<f64> {return times.map(fn(t)=>t-offset).filter(fn(t)=>t>0f64);}
