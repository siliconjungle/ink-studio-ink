module StudioAnimationRoute;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_raised.ink" as raised;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Grid {length:f64,closed:Bool,samples:u32,pitch:f64,delta:f64,valid:Bool,}
record Query {at:f64,before:f64,after:f64,}
record Direction {valid:Bool,axis:r.Point,}
record Basis {tan:r.Point,up:r.Point,}
record Lookup {index:u32,t:f64,}
record Orientation {right:r.Point,up:r.Point,matrix:r.Matrix,}
record Mount {distance:f64,front:f64,rear:f64,wheels:Bool,}
record Vehicle {distance:f64,active:Bool,tan:r.Point,right:r.Point,up:r.Point,velocity:r.Point,matrix:r.Matrix,}
record Section {from:f64,to:f64,speed:f64,}
record Search {lo:u32,hi:u32,}
record Leg {start:f64,end:f64,from:f64,to:f64,v:f64,a:f64,}
record Stop {at:f64,arrival:f64,departure:f64,}
record Page {legs:List<Leg>,stops:List<Stop>,duration:f64,valid:Bool,}
record Cycle {duration:f64,period:f64,back:f64,length:f64,mode:String,}
record Clock {lap:f64,direction:f64,time:f64,}
record State {distance:f64,travel:f64,speed:f64,direction:f64,lap:f64,stopped:Bool,finished:Bool,}
record Site {forward:Bool,reverse:Bool,at:f64,back:f64,}
record Hit {time:f64,lap:f64,direction:f64,wait:f64,}
record Hits {valid:Bool,rows:List<Hit>,}
record Next {found:Bool,event:Hit,}

fn eps()->f64 {return 1e-8f64;}
fn ceiling(x:f64)->f64 {let neg=0f64-x;let down:f64=floor(neg);return 0f64-down;}
pub fn grid(size:f64,closed:Bool,step:f64,budget:f64)->Grid {
    let samples=math.max(4f64,ceiling(size/step));
    let pitch=size/samples;
    return Grid{length:size,closed:closed,samples:number.uint32(samples),pitch:pitch,
        delta:math.min(pitch*0.5f64,size*0.001f64),valid:samples+1f64<=budget};
}
pub fn spacing(count:u32,offset:f64,pitch:f64)->List<f64> {
    return buffer_fill(count,0f64).freeze().map_indexed(fn(i)=>fn(x)=>offset+f64_from_u32(i)*pitch);
}
pub fn distance(g:Grid,d:f64)->f64 {
    return if g.closed {raised.route_mod(d,g.length)} else {m.clamp(d,0f64,g.length)};
}
pub fn query(g:Grid,d:f64)->Query {
    return Query{at:distance(g,d),before:distance(g,d-g.delta),after:distance(g,d+g.delta)};
}
pub fn normalize(p:r.Point)->Direction {return Direction{valid:m.len(p)>=eps(),axis:m.unit(p)};}
pub fn tangent(before:r.Point,after:r.Point)->Direction {
    let v=r.sub(after,before);
    return Direction{valid:m.len(v)>eps(),axis:m.unit(v)};
}
fn perpendicular(up:r.Point,tan:r.Point)->r.Point {
    let projected=m.mad(up,tan,-r.dot(up,tan));
    return if m.len(projected)>eps() {m.unit(projected)} else {m.perp(tan)};
}
fn transport(up:r.Point,a:r.Point,b:r.Point)->r.Point {
    let axis=r.cross(a,b);
    let s=m.len(axis);
    let c=m.clamp(r.dot(a,b),-1f64,1f64);
    let delta=if s>eps() {r.apply(m.rot(r.scale(axis,1f64/s),math.atan2(s,c)),up)}
        else {if c<0f64 {r.apply(m.rot(up,r.pi()),up)} else {up}};
    return perpendicular(delta,b);
}
pub fn axes(previous:Basis,tangents:List<r.Point>,start:Bool)->List<r.Point> {
    var prior:Basis=previous;
    var out:Buffer<r.Point>=Buffer.empty();
    for tan in tangents {
        let up=if start&&out.len()==0 {perpendicular(prior.up,tan)} else {transport(prior.up,prior.tan,tan)};
        out=out.push(up);
        prior=Basis{tan:tan,up:up};
    }
    return out.freeze();
}
pub fn twist(first:Basis,last:Basis)->f64 {
    return math.atan2(r.dot(first.tan,r.cross(last.up,first.up)),r.dot(last.up,first.up));
}
pub fn lookup(g:Grid,d:f64)->Lookup {
    let q=d/g.pitch;
    let i=math.min(f64_from_u32(g.samples)-1f64,floor(q));
    return Lookup{index:number.uint32(i),t:q-i};
}
pub fn vertical(g:Grid,d:f64,t:f64,tan:r.Point,a:Basis,b:Basis,twist:f64,up:r.Point,upright:Bool)->r.Point {
    let left=transport(a.up,a.tan,tan);
    let right=transport(b.up,b.tan,tan);
    let normal=perpendicular(m.lerp(left,right,t),tan);
    let corrected=if g.closed {r.apply(m.rot(tan,twist*d/g.length),normal)} else {normal};
    if !upright {return corrected;}
    let projected=m.mad(up,tan,-r.dot(up,tan));
    let weight=r.sat(m.len(projected)/0.15f64);
    return perpendicular(m.lerp(corrected,m.norm(projected,corrected),weight),tan);
}
pub fn ahead(d:f64,offset:f64)->f64 {return d+offset;}
pub fn automatic(tan:r.Point,next:r.Point,normal:r.Point,gain:f64,limit:f64)->f64 {
    return m.clamp(-r.dot(r.cross(tan,next),normal)*gain,-limit,limit);
}
pub fn bank(tan:r.Point,normal:r.Point,angle:f64)->Orientation {
    let up=r.apply(m.rot(tan,angle),normal);
    let right=m.unit(r.cross(up,tan));
    let vertical=m.unit(r.cross(tan,right));
    return Orientation{right:right,up:vertical,matrix:m.cols(right,vertical,tan)};
}
pub fn mount(distance:f64,direction:f64,offset:f64,wheelbase:f64)->Mount {
    let at=distance-direction*offset;
    return Mount{distance:at,front:at+wheelbase*0.5f64,rear:at-wheelbase*0.5f64,wheels:wheelbase>eps()};
}
pub fn vehicle(g:Grid,s:State,mount:Mount,basis:Basis,front:r.Point,rear:r.Point)->Vehicle {
    let axle=r.sub(front,rear);
    let axis=if mount.wheels&&m.len(axle)>eps() {m.unit(axle)} else {basis.tan};
    let tan=r.scale(axis,s.direction);
    let up=perpendicular(basis.up,tan);
    let right=m.unit(r.cross(up,tan));
    let active=g.closed||(mount.distance>=0f64&&mount.distance<=g.length);
    return Vehicle{distance:distance(g,mount.distance),active:active,tan:tan,right:right,up:up,
        velocity:r.scale(basis.tan,s.speed*s.direction),matrix:m.cols(right,up,tan)};
}

// Neighbouring stops need an intermediate acceleration node. Other
// midpoint samples are used to resolve the local speed limit.
pub fn middle(distances:List<f64>)->List<f64> {
    return distances.drop(1).map_indexed(fn(i)=>fn(d)=>(d+distances.at_or(i,0f64))*0.5f64);
}
fn limit(mid:f64,velocity:f64,sections:List<Section>)->f64 {
    var value:f64=velocity;
    for s in sections {if mid>=s.from&&mid<=s.to {value=math.min(value,s.speed);}}
    return value;
}
fn cap(stopped:Bool,i:u32,speeds:List<f64>)->f64 {
    let left=if i==0 {0} else {i-1};
    let low=speeds.at_or(left,0f64);
    return if stopped {0f64} else {math.min(low,speeds.at_or(i,low))};
}
fn envelope(speeds:List<f64>,distances:List<f64>,acceleration:f64,closed:Bool)->List<f64> {
    let last=length(speeds)-1;
    var out:Buffer<f64>=buffer(speeds);
    if closed {
        let seam=math.min(speeds.at_or(last,0f64),speeds.at_or(0,0f64));
        out=out.set(0,seam);
        out=out.set(last,seam);
    }
    var i:u32=1;
    for d in distances.drop(1) {
        let v=out.at_or(i-1,0f64);
        let high=sqrt(v*v+2f64*acceleration*(d-distances.at_or(i-1,0f64)));
        let value=math.min(out.at_or(i,0f64),high);
        out=out.set(i,value);
        i=i+1;
    }
    var j:u32=last;
    for d in distances.drop(1) {
        let v=out.at_or(j,0f64);
        let span=distances.at_or(j,0f64)-distances.at_or(j-1,0f64);
        let high=sqrt(v*v+2f64*acceleration*span);
        let value=math.min(out.at_or(j-1,0f64),high);
        out=out.set(j-1,value);
        j=j-1;
    }
    return out.freeze();
}
pub fn velocities(distances:List<f64>,mid:List<f64>,speeds:List<f64>,sections:List<Section>,
    stopped:List<Bool>,acceleration:f64,closed:Bool)->List<f64> {
    let limits=mid.map_indexed(fn(i)=>fn(d)=>limit(d,speeds.at_or(i,0f64),sections));
    let caps=stopped.map_indexed(fn(i)=>fn(stop)=>cap(stop,i,limits));
    let first=envelope(caps,distances,acceleration,closed);
    return if closed {envelope(first,distances,acceleration,true)} else {first};
}
pub fn page(previous:f64,distances:List<f64>,caps:List<f64>,waits:List<f64>,first:Bool)->Page {
    var duration:f64=previous;
    var legs:Buffer<Leg>=Buffer.empty();
    var stops:Buffer<Stop>=Buffer.empty();
    var valid:Bool=true;
    var i:u32=0;
    for d in distances {
        if i>0 {
            let from=distances.at_or(i-1,0f64);
            let v=caps.at_or(i-1,0f64);
            let end=caps.at_or(i,0f64);
            let dt=2f64*(d-from)/(v+end);
            if !raised.route_positive(dt) {valid=false;}
            legs=legs.push(Leg{start:duration,end:duration+dt,from:from,to:d,v:v,a:(end-v)/dt});
            duration=duration+dt;
        }
        if first||i>0 {
            let wait=waits.at_or(i,0f64);
            stops=stops.push(Stop{at:d,arrival:duration,departure:duration+wait});
            if wait>0f64 {
                legs=legs.push(Leg{start:duration,end:duration+wait,from:d,to:d,v:0f64,a:0f64});
                duration=duration+wait;
            }
        }
        i=i+1;
    }
    return Page{legs:legs.freeze(),stops:stops.freeze(),duration:duration,valid:valid};
}
pub fn cycle(duration:f64,length:f64,mode:String,startWait:f64,endWait:f64)->Cycle {
    let back=duration*2f64-endWait;
    return Cycle{duration:duration,length:length,mode:mode,back:back,period:if mode=="pingpong" {back-startWait} else {duration}};
}
fn narrow(s:Search,values:List<f64>,at:f64)->Search {
    let mid=s.lo+quot_or(s.hi-s.lo,2,0);
    return if values.at_or(mid,0f64)<=at {Search{..s,lo:mid}} else {Search{..s,hi:mid}};
}
pub fn bracket(values:List<f64>,at:f64)->u32 {
    let initial=Search{lo:0,hi:length(values)};
    let result=repeat_until(32,initial,fn(s)=>s.hi<=s.lo+1,fn(i)=>fn(s)=>narrow(s,values,at));
    return result.lo;
}
pub fn invert(leg:Leg,distance:f64)->f64 {
    let span=distance-leg.from;
    let discriminant=math.max(0f64,leg.v*leg.v+2f64*leg.a*span);
    let elapsed=if leg.a==0f64 {span/leg.v} else {2f64*span/(leg.v+sqrt(discriminant))};
    return leg.start+elapsed;
}
pub fn clock(c:Cycle,time:f64)->Clock {
    let quotient=time/c.period;
    let lap=if c.mode=="once" {0f64} else {floor(quotient)};
    let phase=if c.mode=="once" {m.clamp(time,0f64,c.duration)} else {raised.route_mod(time,c.period)};
    let reverse=c.mode=="pingpong"&&phase>=c.duration;
    return Clock{lap:lap,direction:if reverse {-1f64} else {1f64},time:if reverse {c.back-phase} else {phase}};
}
pub fn state(c:Cycle,t:Clock,time:f64,leg:Leg)->State {
    let dt=m.clamp(t.time-leg.start,0f64,leg.end-leg.start);
    let d=m.clamp(leg.from+leg.v*dt+0.5f64*leg.a*dt*dt,leg.from,leg.to);
    let speed=if c.mode=="once"&&(time<0f64||time>=c.duration) {0f64} else {math.max(0f64,leg.v+leg.a*dt)};
    let travel=if c.mode=="pingpong" {t.lap*2f64*c.length+(if t.direction<0f64 {2f64*c.length-d} else {d})}
        else {t.lap*c.length+d};
    return State{distance:d,travel:travel,speed:speed,direction:t.direction,lap:t.lap,stopped:speed<eps(),
        finished:c.mode=="once"&&time>=c.duration};
}
pub fn velocity(s:State)->f64 {return s.speed*s.direction;}
pub fn site(c:Cycle,at:f64,offset:f64)->Site {
    let d=at+offset;
    let back=at-offset;
    let forward=c.mode=="loop"||(d>=0f64&&d<=c.length&&!(c.mode=="pingpong"&&d==0f64));
    return Site{forward:forward,reverse:c.mode=="pingpong"&&back>=0f64&&back<c.length,
        at:if c.mode=="loop" {raised.route_mod(d,c.length)} else {d},back:back};
}
pub fn reverse(c:Cycle,departure:f64)->f64 {return c.back-departure;}
fn first_lap(c:Cycle,minimum:f64,phase:f64)->f64 {
    let q=(minimum-phase)/c.period;
    return if c.mode=="once" {0f64} else {floor(q)+1f64};
}
fn hit(c:Cycle,from:f64,phase:f64,reverse:Bool,lap:f64)->Hit {
    let time=lap*c.period+phase;
    return Hit{time:time,lap:lap,direction:if reverse {-1f64} else {1f64},wait:time-from};
}
pub fn hits(c:Cycle,from:f64,to:f64,lead:f64,phase:f64,reverse:Bool,budget:u32,remaining:u32)->Hits {
    let minimum=from+lead;
    let first=first_lap(c,minimum,phase);
    let q=(to-phase)/c.period;
    let last=if c.mode=="once" {0f64} else {floor(q)};
    let count=math.max(0f64,last-first+1f64);
    if count>f64_from_u32(budget) {return Hits{valid:false,rows:[]};}
    var out:Buffer<Hit>=Buffer.empty();
    let laps=buffer_fill(number.uint32(count),0f64).freeze().map_indexed(fn(i)=>fn(x)=>first+f64_from_u32(i));
    for lap in laps {
        let event=hit(c,from,phase,reverse,lap);
        if event.time>minimum&&event.time<=to {out=out.push(event);}
    }
    let valid=out.len()<=remaining;
    return Hits{valid:valid,rows:out.freeze()};
}
pub fn next(c:Cycle,from:f64,lead:f64,phase:f64,reverse:Bool,best:f64)->Next {
    let minimum=from+lead;
    let event=hit(c,from,phase,reverse,first_lap(c,minimum,phase));
    return Next{found:event.time>minimum&&event.time<best,event:event};
}
