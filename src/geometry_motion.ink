module StudioGeometryMotion;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as profile;
import "geometry_spatial.ink" as spatial;
import "geometry_surface.ink" as surface;
import "js_number.ink" as number;

pub fn wrap(value:f64,period:f64)->f64 {
    let rem=number.remainder(value,period);
    if rem<0f64 { return number.remainder(rem+period,period); }
    return if rem==0f64 { 0f64 } else { rem };
}
pub fn delta(value:f64,origin:f64,period:f64)->f64 {
    let raw=value-origin;
    let d=if m.abs(raw)>=period { wrap(value,period)-wrap(origin,period) } else { raw };
    if d>=period/2f64 { return d-period; }
    if d< -period/2f64 { return d+period; }
    return d;
}
pub fn unwrap(values:List<f64>,period:f64)->List<f64> {
    let data=values.map(fn(v)=>wrap(v,period));
    if length(data)<2 { return data; }
    let keys=data.map_indexed(fn(i)=>fn(v)=>spatial.SortKey{value:v,rank:f64_from_u32(i),slot:i});
    let order=spatial.order(keys).map(fn(i)=>data.at_or(i,0f64));
    var start:f64=order.at_or(0,0f64);
    var largest:f64=period-order.at_or(length(order)-1,0f64)+start;
    var prior:f64=start;
    for x in order.drop(1) {
        let gap=x-prior;
        if gap>largest { largest=gap;start=x; }
        prior=x;
    }
    return data.map(fn(x)=>if x<start { x+period } else { x });
}
record Loop { starts:List<f64>,length:f64,valid:Bool, }
pub fn loop(lengths:List<f64>)->Loop {
    var starts:Buffer<f64>=Buffer.empty();
    var total:f64=0f64;
    var valid:Bool=true;
    for n in lengths {
        starts=starts.push(total);
        let next=total+n;
        valid=valid && is_finite(next) && next>total;
        total=next;
    }
    return Loop{starts:starts.freeze(),length:total,valid:valid};
}
record Window { lo:u32,hi:u32, }
fn search(values:List<f64>,target:f64,window:Window)->Window {
    let mid=quot_or(window.lo+window.hi,2,0);
    if values.at_or(mid,0f64)<=target { return Window{..window,lo:mid}; }
    return Window{..window,hi:mid};
}
fn locateIndex(starts:List<f64>,at:f64)->u32 {
    let all=Window{lo:0,hi:length(starts)};
    return repeat_until(32,all,fn(w)=>w.lo+1>=w.hi,fn(i)=>fn(w)=>search(starts,at,w)).lo;
}
record Station { index:u32,fraction:f64, }
pub fn locate(loop:Loop,lengths:List<f64>,position:f64)->Station {
    let target=wrap(position,loop.length);
    let i=locateIndex(loop.starts,target);
    return Station{index:i,fraction:(target-loop.starts.at_or(i,0f64))/lengths.at_or(i,1f64)};
}
pub fn station(start:f64,width:f64,fraction:f64)->f64 { return start+width*fraction; }

record Knot { at:f64,p:r.Point,velocity:r.Point,provided:Bool, }
fn empty()->Knot { return Knot{at:0f64,p:r.zero(),velocity:r.zero(),provided:false}; }
fn velocity(points:List<Knot>,k:Knot,i:u32,period:f64,tension:f64)->Knot {
    if k.provided { return k; }
    let n=length(points);
    let a=points.at_or(rem_or(i+n-1,n,0),k);
    let b=points.at_or(rem_or(i+1,n,0),k);
    let span=b.at-a.at+(if i==0 || i==n-1 { 1f64 } else { 0f64 });
    return Knot{..k,velocity:r.scale(r.sub(b.p,a.p),(1f64-tension)/(period*span))};
}
pub fn knots(points:List<Knot>,period:f64,tension:f64)->List<Knot> {
    return points.map_indexed(fn(i)=>fn(k)=>velocity(points,k,i,period,tension));
}
record Route { phase:f64,segment:u32,point:r.Point,velocity:r.Point, }
fn blend(a:r.Point,x:f64,b:r.Point,y:f64)->r.Point { return r.add(r.scale(a,x),r.scale(b,y)); }
fn hermite(a:Knot,b:Knot,duration:f64,t:f64,phase:f64,i:u32)->Route {
    let x=t*t;
    let y=x*t;
    let p=blend(a.p,2f64*y-3f64*x+1f64,b.p,-2f64*y+3f64*x);
    let dp=blend(a.velocity,y-2f64*x+t,b.velocity,y-x);
    let v=m.divide(blend(a.p,6f64*x-6f64*t,b.p,-6f64*x+6f64*t),duration);
    let velocity=m.mad(m.mad(v,a.velocity,3f64*x-4f64*t+1f64),b.velocity,3f64*x-2f64*t);
    return Route{phase:phase,segment:i,point:m.mad(p,dp,duration),velocity:velocity};
}
pub fn trajectory(points:List<Knot>,time:f64,period:f64)->Route {
    let rem=number.remainder(time,period);
    let phase=(if rem==0f64 { 0f64 } else { if rem<0f64 { rem+period } else { rem } })/period;
    let i=locateIndex(points.map(fn(v)=>v.at),phase);
    let a=points.at_or(i,empty());
    let b=points.at_or(rem_or(i+1,length(points),0),a);
    let span=(if i+1==length(points) { 1f64 } else { b.at })-a.at;
    return hermite(a,b,span*period,(phase-a.at)/span,phase,i);
}

// Surface flags are per sample time: carriers can change their chart during
// transport. Integrating in the lifted frame avoids discontinuous velocities.
record Domain { lo:profile.UV,hi:profile.UV,u:Bool,v:Bool,lift:Bool, }
fn coordinate(x:f64,lo:f64,hi:f64,periodic:Bool,lift:Bool)->f64 {
    if periodic { return if lift { x } else { lo+surface.periodic(x-lo,hi-lo) }; }
    return m.clamp(x,lo,hi);
}
pub fn normalize(at:profile.UV,d:Domain)->profile.UV {
    return profile.uv(coordinate(at.x,d.lo.x,d.hi.x,d.u,d.lift),coordinate(at.y,d.lo.y,d.hi.y,d.v,d.lift));
}
record Axes { normal:r.Point,tangent:r.Point,bitangent:r.Point, }
pub fn axes(n:r.Point,ref:List<r.Point>)->Axes {
    let normal=m.unit(n);
    let fallback=if m.abs(normal.x)<0.85f64 { r.point(1f64,0f64,0f64) } else { r.point(0f64,0f64,1f64) };
    let source=ref.at_or(0,fallback);
    let flat=m.mad(source,normal,-r.dot(source,normal));
    let tangent=if m.len(flat)>1e-10f64 { m.unit(flat) } else { m.unit(r.cross(fallback,normal)) };
    return Axes{normal:normal,tangent:tangent,bitangent:r.cross(normal,tangent)};
}
record Differential { a:profile.UV,b:profile.UV,span:f64, }
fn shifted(v:profile.UV,u:Bool,n:f64)->profile.UV {
    return if u { profile.uv(n,v.y) } else { profile.uv(v.x,n) };
}
pub fn difference(at:profile.UV,d:Domain,u:Bool,epsilon:f64)->Differential {
    let lo=if u { d.lo.x } else { d.lo.y };
    let hi=if u { d.hi.x } else { d.hi.y };
    let x=if u { at.x } else { at.y };
    let periodic=if u { d.u } else { d.v };
    let h=r.min(epsilon,(hi-lo)*0.15f64);
    let a=if periodic { x-h } else { r.max(lo,x-h) };
    let b=if periodic { x+h } else { r.min(hi,x+h) };
    return Differential{a:normalize(shifted(at,u,a),d),b:normalize(shifted(at,u,b),d),span:b-a};
}
pub fn derivative(a:r.Point,b:r.Point,span:f64)->r.Point { return r.scale(r.sub(b,a),1f64/span); }
pub fn speed(du:r.Point,dv:r.Point,v:r.Point)->profile.UV {
    let a=r.dot(du,du);
    let b=r.dot(du,dv);
    let c=r.dot(dv,dv);
    let u=r.dot(du,v);
    let w=r.dot(dv,v);
    let det=a*c-b*b;
    if det<=1e-10f64*a*c || det<=1e-24f64 { return profile.uv(0f64,0f64); }
    return profile.uv((c*u-b*w)/det,(a*w-b*u)/det);
}
pub fn midpoint(at:profile.UV,v:profile.UV,d:Domain,h:f64)->profile.UV {
    return normalize(profile.uv(at.x+v.x*h/2f64,at.y+v.y*h/2f64),d);
}
record Step { uv:profile.UV,active:Bool, }
pub fn advance(at:profile.UV,v:profile.UV,d:Domain,h:f64,stop:Bool)->Step {
    let dest=profile.uv(at.x+h*v.x,at.y+h*v.y);
    let x=d.u || (dest.x>=d.lo.x && dest.x<=d.hi.x);
    let y=d.v || (dest.y>=d.lo.y && dest.y<=d.hi.y);
    return Step{uv:normalize(dest,d),active:!stop || (x&&y)};
}
