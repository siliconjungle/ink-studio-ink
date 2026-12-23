module StudioLensGait;
import "animation_timing.ink" as timing;
import "portlens_performance.ink" as k;
import "js_math.ink" as m;

pub fn smooth(x:f64)->f64 {return k.smooth(k.clamp(x,0f64,1f64));}
pub fn pulse(t:f64,start:f64,peak:f64,end:f64)->f64 {
    return smooth((t-start)/(peak-start))*smooth((end-t)/(end-peak));
}
record Step {z:f64,height:f64,swing:f64,roll:f64,planted:Bool,}
pub fn stride(phase:f64,span:f64,duty:f64,lift:f64,curl:f64)->Step {
    let t=k.wrap(phase);
    if t<duty {return Step{z:span*(duty*0.5f64-t),height:0f64,swing:0f64,roll:0f64,planted:true};}
    let u=(t-duty)/(1f64-duty);
    let s=k.swing(u,span,duty,lift,curl,pulse(u,0f64,0.3f64,0.71f64));
    return Step{z:s.z,height:s.height,swing:s.swing,roll:s.roll,planted:false};
}
pub fn spring(value:f64,v:f64,target:f64,dt:f64,hz:f64,damping:f64,limit:f64)->List<f64> {
    if dt<=0f64 {return [value,v];}
    let result=timing.spring(value,v,target,dt,6.283185307179586f64*hz,damping);
    let x=result.at_or(0,0f64);
    let velocity=result.at_or(1,0f64);
    if m.abs(x)>limit {
        let bounded=k.clamp(x,-limit,limit);
        return [bounded,if bounded*velocity>0f64 {0f64} else {velocity}];
    }
    return result;
}
record Key {at:f64,value:f64,ease:String,bezier:List<f64>,}
pub fn curve(keys:List<Key>,looping:Bool,start:f64,end:f64,time:f64)->f64 {
    let t=if looping {start+k.wrap((time-start)/(end-start))*(end-start)} else {time};
    let zero=Key{at:0f64,value:0f64,ease:"",bezier:[]};
    let first=keys.at_or(0,zero);
    let last=keys.at_or(length(keys)-1,zero);
    if t<=first.at {return first.value;}
    if t>=last.at {return last.value;}
    var a:Key=first;
    var b:Key=last;
    var found:Bool=false;
    for key in keys {
        if !found {
            if key.at>t {b=key;found=true;} else {a=key;}
        }
    }
    let u=timing.ease((t-a.at)/(b.at-a.at),a.ease,a.bezier);
    return a.value+(b.value-a.value)*u;
}
