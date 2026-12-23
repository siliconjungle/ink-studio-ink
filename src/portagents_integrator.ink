module StudioIntegrator;
import "portagents_integratormath.ink" as k;
import "portagents_contract.ink" as c;
import "js_math.ink" as m;

pub fn id(name:String)->Bool {return c.identifier(name,false);}
pub fn integer(n:f64,lo:f64,hi:f64)->Bool {return c.integer(n,lo,hi);}
pub fn defaultMinimum(step:f64,limit:f64)->f64 {return m.min(step,limit)*0.000001f64;}
pub fn stepCap(step:f64,event:f64,hasEvents:Bool)->f64 {return if hasEvents {m.min(step,event)} else {step};}
pub fn validTarget(time:f64,target:f64)->Bool {return target>=time&&is_finite(target-time);}
pub fn stageTimes(time:f64,end:f64,dt:f64)->List<f64> {return [time+dt*0f64,time+dt*0.5f64,time+dt*0.5f64,end];}
pub fn stage(state:List<f64>,dt:f64,index:u32,slope:List<f64>)->List<f64> {
    let weight=if index==3 {1f64} else {0.5f64};
    return state.map_indexed(fn(i)=>fn(x)=>k.stage(x,dt,weight,slope.at_or(i,0f64)));
}
pub fn combine(state:List<f64>,dt:f64,a:List<f64>,b:List<f64>,d:List<f64>,e:List<f64>)->List<f64> {
    return state.map_indexed(fn(i)=>fn(x)=>k.combine(x,dt,a.at_or(i,0f64),b.at_or(i,0f64),d.at_or(i,0f64),e.at_or(i,0f64)));
}
pub fn semi(state:List<f64>,dt:f64,force:List<f64>)->List<f64> {
    let n=length(force);
    let velocity=force.map_indexed(fn(i)=>fn(x)=>k.velocity(state.at_or(i+n,0f64),dt,x));
    let position=velocity.map_indexed(fn(i)=>fn(x)=>k.position(state.at_or(i,0f64),dt,x));
    return position.concat(velocity);
}
record Trial {error:f64,component:u32,}
pub fn trial(state:List<f64>,out:List<f64>,coarse:List<f64>,absolute:List<f64>,relative:f64)->Trial {
    var error:f64=0f64;
    var component:u32=0;
    var i:u32=0;
    for fine in out {
        let scale=k.scale(absolute.at_or(i,0f64),relative,state.at_or(i,0f64),fine);
        let rough=coarse.at_or(i,0f64);
        let correction=k.correction(fine-rough,fine,rough);
        let ratio=m.abs(correction)/scale;
        if ratio>error {error=ratio;component=i;}
        i=i+1;
    }
    return Trial{error:error,component:component};
}
record Span {end:f64,dt:f64,valid:Bool,}
pub fn propose(time:f64,target:f64,step:f64,limit:f64)->Span {
    let span=m.min(step,limit);
    let remaining=target-time;
    let proposed=time+span;
    let end=if remaining-span<=k.roundoff(time,target,span) {target} else {m.min(target,proposed)};
    return Span{end:end,dt:end-time,valid:proposed>time||remaining<=span};
}
record Decision {next:f64,accepted:Bool,possible:Bool,}
pub fn adapt(time:f64,end:f64,dt:f64,error:f64,minimum:f64,maximum:f64)->Decision {
    let growth=if error==0f64 {4f64} else {m.max(0.2f64,m.min(4f64,0.9f64*m.pow(error,-0.2f64)))};
    let next=m.max(minimum,m.min(maximum,dt*growth));
    return Decision{next:next,accepted:error<=1f64,possible:dt>minimum&&time+next<end};
}
pub fn crossing(a:f64,b:f64,direction:String)->Bool {
    return (direction!="falling"&&a<0f64&&b>=0f64)||(direction!="rising"&&a>0f64&&b<=0f64);
}
record Bisect {mid:f64,done:Bool,}
pub fn bisect(lo:f64,hi:f64,tolerance:f64)->Bisect {
    let mid=lo+(hi-lo)/2f64;
    return Bisect{mid:mid,done:hi-lo<=tolerance||mid==lo||mid==hi};
}
pub fn sameSide(value:f64,before:f64)->Bool {return (value<0f64)==(before<0f64);}
pub fn midpoint(time:f64,dt:f64)->f64 {return time+dt/2f64;}
pub fn delta(end:f64,start:f64)->f64 {return end-start;}
pub fn maxDuration(previous:f64,end:f64,time:f64)->f64 {return m.max(previous,end-time);}
record Due {indices:List<u32>,at:f64,valid:Bool,}
pub fn due(times:List<f64>,time:f64,end:f64,tolerance:f64,prior:u32,limit:u32)->Due {
    var earliest:f64=end;
    for t in times {earliest=m.min(earliest,t);}
    var indices:Buffer<u32>=Buffer.empty();
    var at:f64=earliest;
    var i:u32=0;
    for t in times {
        if t-earliest<=tolerance {indices=indices.push(i);at=m.max(at,t);}
        i=i+1;
    }
    let order=indices.freeze();
    return Due{indices:order,at:at,valid:at>time&&prior+length(order)<=limit};
}
pub fn invariant(actual:f64,expected:f64)->List<f64> {
    return [actual-expected,m.max(m.abs(actual),m.abs(expected))];
}
