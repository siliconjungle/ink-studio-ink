module Studio.GeometryRoutesStairs;
import "geometry_routes.ink" as r;
import "geometry_routes_strips.ink" as strips;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "js_math.ink" as js;
import "rig.ink" as v;

// A convex landing is optional. With one, the full tread width and a
// small edge allowance must fit the exposed edge before probing terrain.
record Platform {outline:List<p.UV>,width:f64,}
record Options {
    platform:Option<Platform>,rise:f64,tread:f64,minRise:f64,maxRise:f64,minRun:f64,maxRun:f64,step:f64,budget:u32,
}
record Flight {landing:v.Point,toe:v.Point,axis:v.Point,run:f64,climb:f64,risers:f64,tread:f64,rise:f64,}
pub fn defaults()->Options {
    return Options{platform:None,rise:0.18f64,tread:0.24f64,minRise:0.09f64,maxRise:1.05f64,
        minRun:0.25f64,maxRun:3.2f64,step:0.06f64,budget:256};
}
fn valid(o:Options)->Bool {
    return strips.positive(o.rise)&&strips.positive(o.tread)&&strips.positive(o.step)&&
        strips.positive(o.minRise)&&is_finite(o.maxRise)&&o.maxRise>=o.minRise&&
        strips.positive(o.minRun)&&is_finite(o.maxRun)&&o.maxRun>=o.minRun&&o.budget>0&&o.budget<=2048;
}
fn area(outline:List<p.UV>)->f64 {
    var sum:f64=0f64;
    var i:u32=0;
    for a in outline {
        let b=plan.next(outline,i);
        sum=sum+a.x*b.y-a.y*b.x;
        i=i+1;
    }
    return sum;
}
record Interval {low:f64,high:f64,blocked:Bool,issue:String,}
record Dock {platform:Platform,origin:p.UV,axis:p.UV,side:p.UV,sign:f64,}
fn distance(a:p.UV,q:p.UV,n:p.UV)->f64 {return plan.dot(plan.sub(q,a),n);}
fn narrow(w:Interval,d:Dock,i:u32)->Interval {
    if w.blocked || w.issue!="" {return w;}
    let ring=d.platform.outline;
    let a=p.get(ring,i);
    let delta=plan.sub(plan.next(ring,i),a);
    let size=plan.size(delta);
    if size<1e-8f64 {return Interval{..w,issue:"Stair docking needs distinct outline edges"};}
    let n=p.uv(-d.sign*delta.y/size,d.sign*delta.x/size);
    if foldl(ring,false,fn(q)=>fn(bad)=>bad || distance(a,q,n)< -1e-7f64) {
        return Interval{..w,issue:"Stair docking requires a convex outline"};
    }
    let at=distance(a,d.origin,n);
    let pad=0.004f64+m.abs(plan.dot(d.side,n))*d.platform.width/2f64;
    let along=plan.dot(d.axis,n);
    if m.abs(along)<1e-8f64 {return Interval{..w,blocked:at<pad};}
    let edge=(pad-at)/along;
    if along<0f64 {return Interval{..w,high:js.min(w.high,edge)};}
    return Interval{..w,low:js.max(w.low,edge)};
}
fn dock(landing:v.Point,axis:v.Point,platform:Platform)->Result<Option<v.Point>,String> {
    let n=length(platform.outline);
    if n<3 || n>256 || !strips.valid(platform.outline) || !strips.positive(platform.width) {
        return Err("Stair docking needs a convex XZ outline and positive width");
    }
    let signed=area(platform.outline);
    if m.abs(signed)<1e-8f64 {return Err("Stair docking needs nonzero area");}
    let context=Dock{platform:platform,origin:plan.vec(landing),axis:plan.vec(axis),
        side:p.uv(-axis.z,axis.x),sign:js.sign(signed)};
    let range=Interval{low: -js.infinity(),high:js.infinity(),issue:"",blocked:false};
    let fit=foldl(p.indices(n),range,fn(i)=>fn(w)=>narrow(w,context,i));
    if fit.issue!="" {return Err(fit.issue);}
    if fit.blocked || !is_finite(fit.high) || fit.low>fit.high {return Ok(None);}
    return Ok(Some(m.mad(landing,axis,fit.high)));
}

record Probe {run:f64,y:f64,}
record Scan {samples:List<Probe>,found:Option<Flight>,stopped:Bool,issue:String,}
record Request {start:v.Point,axis:v.Point,o:Options,count:f64,}
fn obstructs(row:Probe,flight:Flight)->Bool {
    let index=js.max(1f64,flight.risers-floor(row.run/flight.tread));
    return row.y>flight.toe.y+index*flight.rise+0.035f64;
}
fn measure(c:Request,s:Scan,point:v.Point,run:f64,y:f64)->Scan {
    if !is_finite(y) {return Scan{..s,stopped:true,issue:"Stair approach height must be finite"};}
    let next=Scan{..s,samples:s.samples.concat([Probe{run:run,y:y}])};
    let climb=c.start.y-y;
    let count=ceil(climb/c.o.rise);
    if climb<c.o.minRise || climb>c.o.maxRise || run<js.max(c.o.minRun,count*c.o.tread) {return next;}
    let flight=Flight{landing:c.start,toe:r.lift(point,y),axis:c.axis,run:run,climb:climb,
        risers:count,tread:run/count,rise:climb/count};
    if foldl(next.samples,false,fn(q)=>fn(bad)=>bad || obstructs(q,flight)) {return next;}
    return Scan{..next,found:Some(flight),stopped:true};
}
record Station {point:v.Point,run:f64,}
fn station(c:Request,i:u32)->Station {
    let run=c.o.maxRun*f64_from_u32(i+1)/c.count;
    return Station{point:m.mad(c.start,c.axis,run),run:run};
}
fn probe(c:Request,s:Scan,q:Station,height:fn(f64,f64)->f64,accept:fn(v.Point)->Bool,inside:fn(v.Point)->Bool)->Scan {
    if !accept(q.point) {return Scan{..s,stopped:true};}
    if inside(q.point) {return Scan{..s,stopped:length(s.samples)>0};}
    return measure(c,s,q.point,q.run,height(q.point.x,q.point.z));
}
fn outcome(result:Scan)->Result<Option<Flight>,String> {
    if result.issue!="" {return Err(result.issue);}
    return Ok(result.found);
}
fn prepare(landing:v.Point,direction:v.Point,o:Options)->Result<Option<Request>,String> {
    let extent=js.hypot(direction.x,direction.z);
    if !r.finite(landing) || !r.finite(direction) || extent<1e-7f64 || !valid(o) {
        return Err("A stair approach needs a landing, horizontal direction, finite constraints and a bounded carrier");
    }
    let count=ceil(o.maxRun/o.step);
    if count>f64_from_u32(o.budget) {return Err("Stair approach exceeds its probe budget");}
    let axis=v.point(direction.x/extent,0f64,direction.z/extent);
    let pin=o.platform.fold(fn(a)=>dock(landing,axis,a),fn(u)=>Ok(Some(landing)))?;
    let start=pin.fold(fn(a)=>a,fn(u)=>landing);
    if pin==None || m.dist(landing,start)>o.maxRun {return Ok(None);}
    return Ok(Some(Request{start:start,axis:axis,o:o,count:count}));
}
pub fn fitStairApproach(landing:v.Point,direction:v.Point,o:Options,height:fn(f64,f64)->f64,
        accept:fn(v.Point)->Bool,inside:fn(v.Point)->Bool)->Result<Option<Flight>,String> {
    let context=prepare(landing,direction,o)?;
    let c=context.fold(fn(q)=>q,fn(u)=>Request{start:landing,axis:direction,o:o,count:0f64});
    if context==None || !accept(c.start) {return Ok(None);}
    let init=Scan{samples:[],found:None,stopped:false,issue:""};
    return outcome(repeat_until(m.unsigned(c.count),init,fn(s)=>s.stopped,
        fn(i)=>fn(s)=>probe(c,s,station(c,i),height,accept,inside)));
}
