module StudioGeometryFlow;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Trace {
    start:r.Point,time:f64,step:f64,minimum:f64,tolerance:f64,maxLength:f64,maxSteps:u32,closeDistance:f64,
}
record State {p:r.Point,t:f64,run:f64,h:f64,sign:f64,accepted:u32,retry:Bool,status:String,}
record Location {p:r.Point,t:f64,}
record Stage {
    origin:r.Point,time:f64,h:f64,k0:r.Point,k1:r.Point,k2:r.Point,index:u32,p:r.Point,t:f64,stalled:Bool,
}
pub fn start(config:Trace,sign:f64)->State {
    return State{p:config.start,t:config.time,run:0f64,h:sign*config.step,sign:sign,accepted:0,retry:false,status:""};
}
// A stage ends at a caller-supplied velocity sample. The two half steps
// start at the same point and the first half's result, respectively.
pub fn begin(state:State,pass:u32,first:r.Point)->Stage {
    let h=if pass==0 {state.h} else {state.h/2f64};
    let p=if pass==2 {first} else {state.p};
    let t=if pass==2 {state.t+h} else {state.t};
    return Stage{origin:p,time:t,h:h,k0:r.zero(),k1:r.zero(),k2:r.zero(),index:0,p:p,t:t,stalled:false};
}
pub fn advance(s:Stage,v:r.Point,normalize:Bool)->Stage {
    let speed=m.len(v);
    if speed<=1e-9f64 {return Stage{..s,stalled:true};}
    let k=if normalize {r.scale(v,1f64/speed)} else {v};
    let half=s.h/2f64;
    if s.index==0 {return Stage{..s,index:1,k0:k,p:m.mad(s.origin,k,half),t:s.time+half};}
    if s.index==1 {return Stage{..s,index:2,k1:k,p:m.mad(s.origin,k,half),t:s.time+half};}
    if s.index==2 {return Stage{..s,index:3,k2:k,p:m.mad(s.origin,k,s.h),t:s.time+s.h};}
    let direction=r.add(r.add(s.k0,k),r.scale(r.add(s.k1,s.k2),2f64));
    return Stage{..s,index:4,p:m.mad(s.origin,direction,s.h/6f64)};
}
pub fn checkpoints(s:State,q:r.Point)->List<Location> {
    let fractions=[0.25f64,0.5f64,0.75f64,1f64];
    let delta=r.sub(q,s.p);
    return fractions.map(fn(f)=>Location{p:m.mad(s.p,delta,f),t:s.t+s.h*f});
}
fn finish(s:State,status:String)->State {return State{..s,retry:false,status:status};}
fn accept(config:Trace,s:State,q:r.Point,error:f64)->State {
    let delta=r.sub(q,s.p);
    let size=m.len(delta);
    if size<=1e-9f64 {return finish(s,"stalled");}
    let f=math.min(1f64,(config.maxLength-s.run)/size);
    let p=m.mad(s.p,delta,f);
    let run=s.run+size*f;
    let accepted=s.accepted+1;
    let h=if config.tolerance>0f64&&error<config.tolerance*0.1f64 {
        s.sign*math.min(config.step,math.abs(s.h)*2f64)
    } else {s.h};
    let next=State{..s,p:p,t:s.t+s.h*f,run:run,h:h,accepted:accepted,retry:false};
    if run>=config.maxLength-1e-9f64 {return finish(next,"length");}
    let distance=config.closeDistance;
    if distance>0f64&&accepted>8&&run>distance*6f64&&m.dist(config.start,p)<=distance {return finish(next,"closed");}
    if accepted>=config.maxSteps {return finish(next,"steps");}
    return next;
}
pub fn commit(config:Trace,s:State,q:r.Point,full:r.Point,stopped:String)->State {
    let error=if config.tolerance>0f64&&stopped=="" {m.dist(q,full)} else {0f64};
    let size=math.abs(s.h);
    if (stopped!=""||error>config.tolerance)&&size>config.minimum&&stopped!="budget"&&stopped!="stalled" {
        return State{..s,retry:true,h:s.sign*math.max(config.minimum,size/2f64)};
    }
    if stopped!="" {return finish(s,stopped);}
    return accept(config,s,q,error);
}
record Joined {distance:f64,status:String,}
pub fn join(a:State,b:State)->Joined {
    let status=if a.status=="budget"||b.status=="budget" {"budget"} else {"both"};
    return Joined{distance:a.run+b.run,status:status};
}

record Settings {
    origin:r.Point,flow:r.Point,up:r.Point,radius:f64,length:f64,width:f64,height:f64,
    circulation:f64,eddies:u32,period:f64,shelter:f64,
}
record Wake {config:Settings,valid:Bool,ahead:r.Point,side:r.Point,vertical:r.Point,ix:f64,iz:f64,step:f64,}
record Eddy {ax:f64,az:f64,envelope:f64,phase:f64,}
record Probe {high:r.Point,low:r.Point,}
record Pair {high:f64,low:f64,}
pub fn wake(c:Settings)->Wake {
    let valid=m.len(c.flow)>=1e-9f64&&m.len(r.cross(c.flow,c.up))>=1e-9f64;
    let ahead=m.unit(c.flow);
    let side=m.unit(r.cross(c.up,ahead));
    let wl=math.max(c.width,c.length/(f64_from_u32(c.eddies)*2.2f64));
    let h=math.max(0.0001f64,math.min(c.radius,c.shelter)*0.13f64);
    return Wake{config:c,valid:valid,ahead:ahead,side:side,vertical:r.cross(ahead,side),
        ix:1f64/(wl*wl),iz:1f64/(c.width*c.width),step:h};
}
fn impulse(w:Wake,e:Eddy,i:u32)->r.Point {
    let c=w.config;
    let shift=e.phase+f64_from_u32(i)/f64_from_u32(c.eddies);
    let phase=shift-floor(shift);
    let sine=math.sin(m.tau()*0.5f64*phase);
    let sign=if rem_or(i,2,0)==1 {-1f64} else {1f64};
    let dx=e.ax-c.radius-phase*c.length;
    let dz=e.az-sign*c.radius*(0.72f64+0.4f64*phase);
    let falloff=math.exp(-0.5f64*(dx*dx*w.ix+dz*dz*w.iz));
    let phi=c.circulation*sign*(sine*sine)*e.envelope*falloff;
    return r.scale(r.sub(r.scale(w.side,dx*w.ix),r.scale(w.ahead,dz*w.iz)),phi);
}
pub fn velocity(w:Wake,p:r.Point,t:f64,distance:f64)->r.Point {
    if distance<=0f64 {return r.zero();}
    let c=w.config;
    let u=r.sub(p,c.origin);
    let y=r.dot(u,w.vertical)/c.height;
    let e=Eddy{ax:r.dot(u,w.ahead),az:r.dot(u,w.side),envelope:math.exp(-0.5f64*(y*y)),
        phase:number.remainder(t,c.period)/c.period};
    var v:r.Point=c.flow;
    for i in 0..30 {
        if i<c.eddies {v=r.add(v,impulse(w,e,i));}
    }
    return v;
}
pub fn probes(p:r.Point,h:f64)->List<Probe> {
    // Keep the two unperturbed coordinates intact when probing a signed axis.
    return [
        Probe{high:r.point(p.x+h,p.y,p.z),low:r.point(p.x-h,p.y,p.z)},
        Probe{high:r.point(p.x,p.y+h,p.z),low:r.point(p.x,p.y-h,p.z)},
        Probe{high:r.point(p.x,p.y,p.z+h),low:r.point(p.x,p.y,p.z-h)}
    ];
}
fn difference(samples:List<Pair>,i:u32)->f64 {
    let pair=samples.at_or(i,Pair{high:0f64,low:0f64});
    return pair.high-pair.low;
}
pub fn shelter(v:r.Point,samples:List<Pair>,distance:f64,radius:f64)->r.Point {
    let n=m.unit(r.point(difference(samples,0),difference(samples,1),difference(samples,2)));
    let inward=math.min(0f64,r.dot(v,n));
    let weight=1f64-math.max(0f64,math.min(1f64,distance/radius));
    return m.mad(v,n,-inward*weight);
}
record Velocities {high:r.Point,low:r.Point,}
fn derivative(values:List<Velocities>,i:u32,h:f64)->r.Point {
    let pair=values.at_or(i,Velocities{high:r.zero(),low:r.zero()});
    return r.scale(r.sub(pair.high,pair.low),0.5f64/h);
}
pub fn curl(values:List<Velocities>,h:f64)->r.Point {
    let x=derivative(values,0,h);
    let y=derivative(values,1,h);
    let z=derivative(values,2,h);
    return r.point(y.z-z.y,z.x-x.z,x.y-y.x);
}
