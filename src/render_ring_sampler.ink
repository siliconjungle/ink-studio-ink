module Studio.RenderRingSampler;

import "rig.ink" as r;
import "portlens_media.ink" as media;

// ripple-field.js. The packet center is measured along the two authored
// axes, in surface coordinates. Pre-project the inputs once per drop.
record Axes {along:r.Point,across:r.Point,}
record Shape {amplitude:f64,scale:f64,width:f64,damping:f64,}
record Drop {at:r.Point,start:f64,period:Option<f64>,strength:f64,}
record Pulse {id:u64,u:f64,v:f64,start:f64,period:f64,strength:f64,}
record Normal {axes:Axes,shape:Shape,speed:f64,sources:List<Pulse>,}
record Slope {du:f64,dv:f64,}
fn drop(at:r.Point)->Drop {return Drop{at:at,start:0f64,period:None,strength:1f64};}
fn finite(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn valid(d:Drop)->Bool {
    return finite(d.at) && is_finite(d.start) && is_finite(d.strength) &&
        d.period.fold(fn(t)=>is_finite(t) && t>0f64,fn(e)=>true);
}
fn project(axes:Axes,d:Drop,id:u64)->Pulse {
    return Pulse{id:id,u:r.dot(d.at,axes.along),v:r.dot(d.at,axes.across),start:d.start,
        period:d.period.fold(fn(t)=>t,fn(e)=>0f64),strength:d.strength};
}
fn front(d:Pulse,speed:f64,time:f64)->f64 {
    return media.wave(time,d.start,speed,d.period);
}
fn addSlope(sum:Slope,shape:Shape,u:f64,v:f64,radius:f64,strength:f64)->Slope {
    let gain=media.ring(u,v,radius,shape.scale,shape.width,shape.damping)*strength;
    return Slope{du:sum.du+u*gain,dv:sum.dv+v*gain};
}
fn offset(a:Axes,p:r.Point)->Slope {
    return Slope{du:r.dot(p,a.along),dv:r.dot(p,a.across)};
}
fn gradient(a:Axes,s:Slope,amount:f64)->r.Point {
    return media.gradient(a.along,a.across,s.du,s.dv,amount);
}
// toolkit.SceneOptics.ringSampler. Passing the live Normal on each call
// reads the latest sources without retaining a separate list in the sampler.
pub fn ringSampler(n:Normal,position:r.Point,time:f64,footprint:f64)->r.Point {
    let amount=media.amplitude(n.shape.amplitude,footprint,n.shape.scale);
    if amount==0f64 || length(n.sources)==0 {return r.zero();}
    let p=offset(n.axes,position);
    var sum:Slope=Slope{du:0f64,dv:0f64};
    for d in n.sources {
        let radius=front(d,n.speed,time);
        if radius>=0f64 {
            sum=addSlope(sum,n.shape,p.du-d.u,p.dv-d.v,radius,d.strength);
        }
    }
    return gradient(n.axes,sum,amount);
}
