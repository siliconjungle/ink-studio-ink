module StudioAnimationTiming;
import "animation_raised.ink" as raised;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as js;
import "js_number.ink" as number;

fn cubic(t:f64,a:f64,b:f64)->f64 {
    let s=1f64-t;
    return 3f64*s*s*t*a+3f64*s*t*t*b+t*t*t;
}
pub fn bezier(t:f64,x1:f64,y1:f64,x2:f64,y2:f64)->f64 {
    var lo:f64=0f64;
    var hi:f64=1f64;
    for i in 0..22 {
        let mid=(lo+hi)/2f64;
        if cubic(mid,x1,x2)<t {lo=mid;} else {hi=mid;}
    }
    return cubic((lo+hi)/2f64,y1,y2);
}
fn bounce(t:f64)->f64 {
    let d=2.75f64;
    if t<1f64/d {return 7.5625f64*t*t;}
    if t<2f64/d {let u=t-1.5f64/d;return 7.5625f64*u*u+0.75f64;}
    if t<2.5f64/d {let u=t-2.25f64/d;return 7.5625f64*u*u+0.9375f64;}
    let u=t-2.625f64/d;
    return 7.5625f64*u*u+0.984375f64;
}
pub fn ease(x:f64,name:String,b:List<f64>)->f64 {
    let t=r.sat(x);
    let a=1f64-t;
    let u=2f64*a;
    if name=="smooth" {return r.smooth(t);}
    if name=="step" {return if t==1f64 {1f64} else {0f64};}
    if name=="step-start" {return if t==0f64 {0f64} else {1f64};}
    if name=="in-quad" {return t*t;}
    if name=="out-quad" {return 1f64-a*a;}
    if name=="in-out-quad" {return if t<0.5f64 {2f64*t*t} else {1f64-u*u/2f64};}
    if name=="in-cubic" || name=="in" {return t*t*t;}
    if name=="out-cubic" || name=="out" {return 1f64-a*a*a;}
    if name=="in-out-cubic" {return if t<0.5f64 {4f64*t*t*t} else {1f64-u*u*u/2f64};}
    if name=="in-sine" {return 1f64-m.cos(t*r.pi()/2f64);}
    if name=="out-sine" {return m.sin(t*r.pi()/2f64);}
    if name=="in-out-sine" {return (1f64-m.cos(t*r.pi()))/2f64;}
    if name=="in-expo" {return if t==0f64 {0f64} else {js.pow(2f64,10f64*t-10f64)};}
    if name=="out-expo" {return if t==1f64 {1f64} else {1f64-js.pow(2f64,-10f64*t)};}
    if name=="in-circ" {return 1f64-sqrt(1f64-t*t);}
    if name=="out-circ" {return sqrt(1f64-a*a);}
    if name=="out-back" || name=="back" {return 1f64-2.70158f64*(a*a*a)+1.70158f64*(a*a);}
    if name=="out-elastic" || name=="elastic" {
        if t==0f64 || t==1f64 {return t;}
        return js.pow(2f64,-10f64*t)*m.sin((t*10f64-0.75f64)*(r.tau()/3f64))+1f64;
    }
    if name=="out-bounce" || name=="bounce" {return bounce(t);}
    if name=="bezier" {return bezier(t,b.at_or(0,0.25f64),b.at_or(1,0.1f64),b.at_or(2,0.25f64),b.at_or(3,1f64));}
    return t;
}
pub fn lerp(a:List<f64>,b:List<f64>,u:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(v)=>r.mix(v,b.at_or(i,0f64),u));
}
// kh-animate.js A.keys. A scalar is one lane. Unlike K.kf, ease
// belongs to the outgoing key. Time is already in the caller's clock:
// neither the final knot nor a missing duration implies a loop.
record Key {at:f64,value:List<f64>,curve:String,bezier:List<f64>,}
pub fn key(at:f64,value:List<f64>)->Key {
    return Key{at:at,value:value,curve:"smooth",bezier:[]};
}
pub fn keys(track:List<Key>,time:f64,fallback:List<f64>)->List<f64> {
    let count=length(track);
    if count==0 {return fallback;}
    let first=track.at_or(0,key(0f64,[]));
    if time<=first.at {return first.value;}
    let last=track.at_or(count-1,first);
    if time>=last.at || count==1 {return last.value;}
    // Upper bound selects the last of coincident interior keys.
    var low:u32=1;
    var high:u32=count-1;
    while low<high limit 32 {
        let mid=low+quot_or(high-low,2,0);
        if track.at_or(mid,last).at>time {high=mid;} else {low=mid+1;}
    }
    let left=track.at_or(low-1,first);
    let right=track.at_or(low,last);
    let name=if left.curve=="" {"smooth"} else {left.curve};
    let u=ease(f64_div(time-left.at,right.at-left.at),name,left.bezier);
    return lerp(left.value,right.value,u);
}
pub fn timed(age:f64,duration:f64,ping:Bool,name:String)->f64 {
    let u=age/duration;
    let x=if ping {1f64-m.abs(number.remainder(u,2f64)-1f64)} else {u};
    return ease(x,name,[]);
}
pub fn wave(age:f64,duration:f64,speed:f64,damping:f64)->f64 {
    return raised.wave(age,duration,speed,damping);
}
pub fn multiplies(name:String)->Bool {
    return raised.multiplies(name);
}
pub fn channel(value:f64,scale:Bool,w:f64)->f64 {
    return if scale {r.max(0.01f64,1f64+value*w)} else {value*w};
}

// Closed-form damped oscillator. The critically damped case is evaluated
// separately because the two real roots coincide.
pub fn spring(value:f64,v:f64,target:f64,dt:f64,f:f64,z:f64)->List<f64> {
    let o=value-target;
    if f==0f64 {return [value+v*dt,v];}
    if z==1f64 {
        let k=v+f*o;
        let decay=js.exp(-f*dt);
        return [target+(o+k*dt)*decay,(v-f*k*dt)*decay];
    }
    if z>1f64 {
        let root=sqrt(z*z-1f64);
        let a=-f/(z+root);
        let b=-f*(z+root);
        let x=(v-b*o)/(a-b);
        let y=o-x;
        let ea=js.exp(a*dt);
        let eb=js.exp(b*dt);
        return [target+x*ea+y*eb,a*x*ea+b*y*eb];
    }
    let d=f*z;
    let w=f*sqrt(1f64-z*z);
    let e=js.exp(-d*dt);
    let s=m.sin(w*dt);
    let c=m.cos(w*dt);
    return [target+e*(o*c+(v+d*o)*s/w),e*(v*c-(d*v+f*f*o)*s/w)];
}
pub fn pose(time:f64,a:List<f64>,b:List<f64>)->List<f64> {
    let begin=a.at_or(0,0f64);
    let span=b.at_or(0,0f64)-begin;
    let f=r.smooth((time-begin)/(if span==0f64 {1f64} else {span}));
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in a {
        if i!=0 {out=out.push(r.mix(x,b.at_or(i,0f64),f));}
        i=i+1;
    }
    return out.freeze();
}
pub fn cardinal(prev:List<f64>,a:List<f64>,b:List<f64>,next:List<f64>,t:f64,curve:f64)->List<f64> {
    let t2=t*t;
    let t3=t2*t;
    let h00=2f64*t3-3f64*t2+1f64;
    let h10=t3-2f64*t2+t;
    let h01=-2f64*t3+3f64*t2;
    let h11=t3-t2;
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in a {
        let y=b.at_or(i,0f64);
        let spline=h00*x+h10*(y-prev.at_or(i,0f64))*0.5f64+h01*y+h11*(next.at_or(i,0f64)-x)*0.5f64;
        out=out.push(r.mix(r.mix(x,y,t),spline,curve));
        i=i+1;
    }
    return out.freeze();
}
fn delta(a:List<f64>,b:List<f64>)->List<f64> {return b.map_indexed(fn(i)=>fn(v)=>v-a.at_or(i,0f64));}
fn magnitude(v:List<f64>)->f64 {
    var high:f64=0f64;
    for x in v {high=r.max(high,m.abs(x));}
    if high==0f64 {return 0f64;}
    var sum:f64=0f64;
    var correction:f64=0f64;
    for x in v {
        let q=x/high;
        let part=q*q-correction;
        let next=sum+part;
        correction=(next-sum)-part;
        sum=next;
    }
    return high*sqrt(sum);
}
pub fn distance(a:List<f64>,b:List<f64>)->f64 {return magnitude(delta(a,b));}
pub fn wrap(value:f64,total:f64,closed:Bool)->f64 {
    return if closed {number.remainder(number.remainder(value,total)+total,total)} else {m.clamp(value,0f64,total)};
}
record PathSample {p:List<f64>,tan:List<f64>,}
pub fn sample(a:List<f64>,b:List<f64>,da:f64,db:f64,d:f64)->PathSample {
    let v=delta(a,b);
    let mag=magnitude(v);
    let size=if mag==0f64 {1f64} else {mag};
    return PathSample{p:lerp(a,b,(d-da)/r.max(1e-9f64,db-da)),tan:v.map(fn(x)=>x/size)};
}

pub fn reduce(op:String,v:List<f64>)->f64 {
    let a=v.at_or(0,js.nan());
    let b=v.at_or(1,js.nan());
    if op=="sub" {return a-b;}
    if op=="div" {return a/b;}
    if op=="pow" {return js.pow(a,b);}
    if op=="mod" {return number.remainder(a,b);}
    if op=="sin" {return js.sin(a);}
    if op=="cos" {return js.cos(a);}
    if op=="exp" {return js.exp(a);}
    if op=="sqrt" {return sqrt(a);}
    if op=="abs" {return js.abs(a);}
    if op=="clamp" {return js.max(b,js.min(v.at_or(2,js.nan()),a));}
    if op=="smooth" {return r.smooth(a);}
    var out:f64=a;
    var first:Bool=true;
    for x in v {
        if !first {
            if op=="add" {out=out+x;}
            if op=="mul" {out=out*x;}
            if op=="min" {out=js.min(out,x);}
            if op=="max" {out=js.max(out,x);}
        }
        first=false;
    }
    return out;
}
