module Studio.ActorPerformance;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_timing.ink" as timing;

// KIT.performanceMotion. A performance owns its tuning and each spring's
// state. Time is in seconds, angles in radians and phase in full strides.
record Limit {name:String,value:f64,}
record Style {
    exaggeration:f64,weight:f64,elasticity:f64,anticipation:f64,followThrough:f64,
    limits:List<Limit>,
}
// Keep authored multipliers intact, including values above one. Each
// performer names the channels that it limits (roll, knee, bank, ...).
// KIT.performanceMotion.style
pub fn style(exaggeration:f64,weight:f64,elasticity:f64,anticipation:f64,followThrough:f64,
    limits:List<Limit>)->Style {
    return Style{exaggeration:exaggeration,weight:weight,elasticity:elasticity,
        anticipation:anticipation,followThrough:followThrough,limits:limits};
}
pub fn limitFor(s:Style,name:String)->Option<f64> {
    var found:Option<f64>=None;
    for entry in s.limits {
        if entry.name==name {found=Some(entry.value);}
    }
    return found;
}

pub fn pulse(t:f64,start:f64,peak:f64,end:f64)->f64 {
    return r.smooth((t-start)/(peak-start))*r.smooth((end-t)/(end-peak));
}
pub fn accent(t:f64,amount:f64,keys:f64)->f64 {
    return t-m.clamp(amount,-0.92f64,0.92f64)*m.sin(t*keys*2f64*r.pi())/(keys*2f64*r.pi());
}

// Scalar adapter for the Studio oscillator. Reset by constructing a fresh
// spring. Hold both channels while paused, including on a repeated pose read.
record Spring {at:f64,v:f64,}
pub fn spring(initial:f64)->Spring {return Spring{at:initial,v:0f64};}
pub fn step(s:Spring,target:f64,dt:f64,hz:f64,damping:f64,limit:f64)->Spring {
    if dt<=0f64 {return s;}
    let pair=timing.spring(s.at,s.v,target,dt,r.tau()*hz,damping);
    let value=pair.at_or(0,s.at);
    let velocity=pair.at_or(1,s.v);
    if m.abs(value)>limit {
        let at=m.clamp(value,-limit,limit);
        return Spring{at:at,v:if at*velocity>0f64 {0f64} else {velocity}};
    }
    return Spring{at:value,v:velocity};
}

// Ease belongs to the outgoing interval. Build and validate a curve once,
// then sample it freely (including backwards and across the loop boundary).
record Key {at:f64,value:f64,ease:String,bezier:List<f64>,}
record Curve {keys:List<Key>,loop:Bool,}
pub fn key(at:f64,value:f64,ease:String)->Key {
    return Key{at:at,value:value,ease:ease,bezier:[]};
}
pub fn curve(keys:List<Key>,loop:Bool)->Result<Curve,String> {
    let first=keys.at_or(0,key(0f64,0f64,""));
    var previous:f64=first.at;
    var last:f64=first.value;
    var count:u32=0;
    var valid:Bool=true;
    for k in keys {
        valid=valid && is_finite(k.at) && is_finite(k.value) && (count==0 || k.at>previous);
        previous=k.at;
        last=k.value;
        count=count+1;
    }
    if count<2 || !valid {return Err("Expected increasing [phase, value, easing?] keys");}
    if loop && first.value!=last {return Err("Loop endpoints must match");}
    return Ok(Curve{keys:keys,loop:loop});
}
pub fn sample(c:Curve,time:f64)->f64 {
    let a=c.keys.at_or(0,key(0f64,0f64,""));
    let b=c.keys.at_or(length(c.keys)-1,a);
    let span=b.at-a.at;
    let t=if c.loop {a.at+m.frac((time-a.at)/span)*span} else {time};
    if t<=a.at {return a.value;}
    if t>=b.at {return b.value;}
    // Pose accents are short tracks. Keep the bracketing pair as the
    // list advances, switching to the next interval on an exact key.
    var left:Key=a;
    var right:Key=a;
    for k in c.keys {
        if right.at<=t {
            left=right;
            right=k;
        }
    }
    let ease=if left.ease=="" {"smooth"} else {left.ease};
    let weight=timing.ease((t-left.at)/(right.at-left.at),ease,left.bezier);
    return r.mix(left.value,right.value,weight);
}

// A negative swing is the planted interval. The foot travels backwards
// at ground speed there and at both ends of the airborne arc.
record Stride {z:f64,height:f64,swing:f64,roll:f64,}
pub fn stride(phase:f64,distance:f64,duty:f64,lift:f64,curl:f64)->Stride {
    let t=m.frac(phase);
    if t<duty {
        return Stride{z:distance*(duty*0.5f64-t),height:0f64,swing:-1f64,roll:0f64};
    }
    let u=(t-duty)/(1f64-duty);
    let s=m.sin(r.pi()*u);
    let c=m.cos(r.pi()*u);
    let arch=s*s;
    let z=distance*(r.smooth(u)-0.5f64*duty-u*(1f64-duty))-curl*pulse(u,0f64,0.3f64,0.71f64);
    return Stride{z:z,height:lift*arch*(1f64+0.38f64*c),swing:u,roll:arch*(0.21f64+0.56f64*c)};
}

// Lower the hip before animation_motion.ik2, reserving its outer epsilon.
pub fn reach(a:f64,b:f64,minFlex:f64)->f64 {
    return r.min(a+b-0.001f64,sqrt(a*a+b*b+2f64*a*b*m.cos(minFlex)));
}
pub fn drop(hip:r.Point,ankle:r.Point,span:f64,maxDrop:f64)->f64 {
    let d=r.sub(hip,ankle);
    return m.clamp(d.y-sqrt(r.max(0f64,span*span-d.x*d.x-d.z*d.z)),0f64,maxDrop);
}
