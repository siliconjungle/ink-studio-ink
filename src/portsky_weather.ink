module StudioSkyWeather;
import "portsky_weather_raised.ink" as w;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

fn pi()->f64 {return 3.141592653589793f64;}
pub fn mix(x:f64,y:f64,t:f64)->f64 {return w.mix(x,y,t);}
pub fn flex(wind:List<f64>)->w.Shape_flex_0 {return w.flex(wind);}
pub fn wave(time:f64,period:f64,phase:f64,amplitude:f64)->f64 {
    return 1f64+amplitude*m.sin(time*pi()*2f64/period+phase);
}
pub fn scale(x:f64,z:f64,v:f64)->List<f64> {return [x*v,z*v];}
pub fn open(x:f64,z:f64,gust:f64,wave:f64,local:Bool)->List<f64> {
    let vx=if local {x*(gust*wave)} else {x*gust*wave};
    let vz=if local {z*(gust*wave)} else {z*gust*wave};
    return [w.clamp(vx,-20f64,20f64),w.clamp(vz,-20f64,20f64)];
}
pub fn cell(x:f64,y:f64,z:f64,spacing:f64)->r.Point {
    return r.point(n.round(x/spacing),n.round(y/spacing),n.round(z/spacing));
}
record Sector {calm:Bool,index:f64,direction:r.Point,}
pub fn sector(x:f64,z:f64)->Sector {
    let index=n.round(m.atan2(z,x)*36f64/pi());
    let angle=index*pi()/36f64;
    return Sector{calm:m.hypot_all([x,z])<1e-6f64,index:index,direction:r.point(-m.cos(angle),0f64,-m.sin(angle))};
}
pub fn probe(cell:r.Point,d:r.Point,spacing:f64,offset:f64)->r.Point {
    return r.point(cell.x*spacing-d.z*offset,cell.y*spacing,cell.z*spacing+d.x*offset);
}
pub fn loss(hit:f64,reach:f64)->f64 {return 1f64-w.smooth(w.clamp(hit/reach,0f64,1f64));}
pub fn shelter(strength:f64,center:f64,left:f64,right:f64,spread:Bool)->f64 {
    let blocked=if spread {0.5f64*center+0.25f64*(left+right)} else {center};
    return 1f64-strength*blocked;
}
pub fn midpoint(a:f64,b:f64)->f64 {return (a+b)*0.5f64;}
record Travel {times:List<f64>,dt:f64,}
pub fn travel(start:f64,end:f64)->Travel {
    let steps=w.clamp(ceil(m.abs(end-start)*16f64),1f64,256f64);
    let dt=(end-start)/steps;
    let times=buffer_fill(n.uint32(steps),0f64).freeze().map_indexed(fn(i)=>fn(v)=>start+(f64_from_u32(i)+0.5f64)*dt);
    return Travel{times:times,dt:dt};
}
pub fn integrate(velocity:List<List<f64>>,dt:f64)->List<f64> {
    var x:f64=0f64;
    var z:f64=0f64;
    for v in velocity {
        x=x+v.at_or(0,0f64)*dt;
        z=z+v.at_or(1,0f64)*dt;
    }
    return [x,z];
}

record Key {at:f64,x:f64,z:f64,ease:String,}
record Waypoint {time:f64,lo:u32,hi:u32,progress:f64,weight:f64,x:f64,z:f64,}
record Index {lo:u32,hi:u32,}
pub fn route(keys:List<Key>,seconds:f64,loop:Bool)->Waypoint {
    let first=keys.at_or(0,Key{at:0f64,x:0f64,z:0f64,ease:"linear"});
    let last=keys.at_or(length(keys)-1,first);
    let duration=last.at-first.at;
    let t=if loop {first.at+n.remainder(n.remainder(seconds-first.at,duration)+duration,duration)} else {seconds};
    if t<=first.at||t>=last.at {
        let i=if t<=first.at {0} else {length(keys)-1};
        let key=keys.at_or(i,first);
        return Waypoint{time:t,lo:i,hi:i,progress:0f64,weight:0f64,x:key.x,z:key.z};
    }
    let index=repeat_until(32,Index{lo:0,hi:length(keys)-1},fn(k)=>k.hi-k.lo<=1,fn(i)=>fn(k)=>bisect(keys,t,k,first));
    let a=keys.at_or(index.lo,first);
    let b=keys.at_or(index.hi,last);
    let progress=(t-a.at)/(b.at-a.at);
    let weight=if a.ease=="hold" {0f64} else {if a.ease=="smooth" {w.smooth(progress)} else {progress}};
    return Waypoint{time:t,lo:index.lo,hi:index.hi,progress:progress,weight:weight,x:w.mix(a.x,b.x,weight),z:w.mix(a.z,b.z,weight)};
}
fn bisect(keys:List<Key>,time:f64,k:Index,first:Key)->Index {
    let mid=wrapping_shr(k.lo+k.hi,1);
    if keys.at_or(mid,first).at<=time {return Index{lo:mid,hi:k.hi};}
    return Index{lo:k.lo,hi:mid};
}
pub fn influence(cx:f64,cz:f64,x:f64,z:f64,rx:f64,rz:f64,feather:f64)->f64 {
    let u=(x-cx)/rx;
    let v=(z-cz)/rz;
    let radius=u*u+v*v;
    if radius>=1f64 {return 0f64;}
    if feather==0f64 {return 1f64;}
    return w.smooth(m.min(1f64,(1f64-sqrt(radius))/feather));
}
pub fn fogStep(x:f64,z:f64,feather:f64)->f64 {return m.max(0.001f64,m.min(x,z)*m.max(0.1f64,feather)*0.4f64);}
pub fn gain(value:f64,full:f64)->f64 {return m.min(1f64,value/full);}
pub fn drying(x:f64,z:f64,speed:f64)->f64 {return gain(m.hypot_all([x,z]),speed);}
pub fn surfaceTick(time:f64,step:f64)->f64 {return m.max(0f64,floor(time/step+1e-9f64));}
pub fn checkpoint(time:f64,tick:f64,step:f64)->Bool {
    let expected=tick*step;
    return m.abs(time-expected)<=m.max(1f64,expected)*1e-8f64;
}
pub fn cadence(seconds:f64,rate:f64)->f64 {return floor(seconds*rate+1e-8f64)/rate;}
pub fn between(time:f64,before:f64,end:f64)->Bool {return time>before&&time<=end;}
pub fn rising(truth:Bool,active:Bool,prior:Bool,condition:Bool)->Bool {return truth&&!active&&(prior||condition);}
pub fn compare(at:f64,order:f64,other:f64,otherOrder:f64)->f64 {
    return if at==other {order-otherOrder} else {at-other};
}
record Candidate {order:u32,at:f64,duration:f64,repeatable:Bool,}
record Decisions {invalid:Bool,accepted:List<u32>,}
pub fn select(events:List<Candidate>,previous:List<f64>)->Decisions {
    var fired:Buffer<f64>=buffer_fill(length(previous),-1f64);
    var accepted:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    var invalid:Bool=false;
    for e in events {
        let current=fired.at_or(e.order,-1f64);
        let last=if current>=0f64 {current} else {previous.at_or(e.order,-1f64)};
        if last<0f64||(e.repeatable&&last!=e.at) {
            if !(e.at+e.duration>e.at) {invalid=true;}
            accepted=accepted.push(i);
            fired=fired.set(e.order,e.at);
        }
        i=i+1;
    }
    return Decisions{invalid:invalid,accepted:accepted.freeze()};
}
