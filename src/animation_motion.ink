module StudioAnimationMotion;
import "rig.ink" as r;
import "geometry_math.ink" as m;

record Limb {mid:r.Point,tip:r.Point,clamped:Bool,}
// Bend in the pole plane. A collapsed target picks a downward axis. Keep
// an epsilon on both reach limits so the elbow never becomes singular.
pub fn ik2(origin:r.Point,target:r.Point,upper:f64,lower:f64,pole:r.Point)->Limb {
    let v=r.sub(target,origin);
    let distance=m.len(v);
    let outer=upper+lower-0.001f64;
    let inner=m.abs(upper-lower)+0.001f64;
    var tip:r.Point=target;
    var d:f64=distance;
    if distance>outer {
        tip=m.mad(origin,v,outer/distance);
        d=outer;
    } else {
        if distance<inner {
            let axis=if distance>1e-6f64 {v} else {r.point(0f64,-1f64,0f64)};
            tip=m.mad(origin,m.unit(axis),inner);
            d=inner;
        }
    }
    let dir=m.unit(r.sub(tip,origin));
    let along=(upper*upper-lower*lower+d*d)/(2f64*d);
    let across=sqrt(r.max(0f64,upper*upper-along*along));
    let bend=m.norm(m.mad(pole,dir,-r.dot(pole,dir)),m.perp(dir));
    return Limb{mid:m.mad(m.mad(origin,dir,along),bend,across),tip:tip,clamped:d!=distance};
}

// KIT.rope follows the shared XPBD solver. A pair of substeps at
// 60 Hz gives the same rest-pose pull as the authored stiffness.
pub fn compliance(stiffness:f64)->f64 {
    let pull=1f64-sqrt(1f64-r.min(0.99f64,stiffness));
    return (1f64/14400f64)*(1f64/pull-1f64);
}
pub fn rest_goal(anchor:r.Point,frame:r.Matrix,rest:r.Point,root:r.Point)->r.Point {
    return r.add(anchor,r.apply(frame,r.sub(rest,root)));
}

record Target {x:f64,z:f64,}
record Stride {step:Bool,goal:Target,}
record Swing {u:f64,lift:f64,p:r.Point,land:Bool,}
pub fn home(x:f64,z:f64,body:r.Point,yaw:f64)->Target {
    let c=m.cos(yaw);
    let s=m.sin(yaw);
    return Target{x:body.x+x*c+z*s,z:body.z-x*s+z*c};
}
pub fn stride(at:r.Point,foot:Target,velocity:r.Point,reach:f64,time:f64,lead:f64,occupied:Bool)->Stride {
    let gap=m.len(r.point(foot.x-at.x,0f64,foot.z-at.z));
    let go=(gap>reach && !occupied) || gap>reach*2.2f64;
    let goal=Target{x:foot.x+velocity.x*time*(1f64+lead),z:foot.z+velocity.z*time*(1f64+lead)};
    return Stride{step:go,goal:goal};
}
pub fn swing(from:r.Point,to:r.Point,u:f64,dt:f64,time:f64,height:f64)->Swing {
    let t=r.min(1f64,u+dt/time);
    let lift=m.sin(r.pi()*t);
    let p=m.lerp(from,to,m.ease("smooth",t));
    return Swing{u:t,lift:if t>=1f64 {0f64} else {lift},p:r.point(p.x,p.y+height*lift,p.z),land:t>=1f64};
}

fn remainder(t:f64,d:f64)->f64 {
    let value=m.abs(t);
    let rem=value-floor(value/d)*d;
    return if t<0f64 {-rem} else {rem};
}
pub fn clip_time(t:f64,d:f64,loop:Bool)->f64 {
    if !loop {return r.min(t,d);}
    return remainder(remainder(t,d)+d,d);
}
// KIT.clip.at, one named scalar channel. The caller names the result
// field, and each destination key carries the easing for its segment.
pub fn clip(t:f64,duration:f64,loop:Bool,first:m.Key,keys:List<m.Key>)->f64 {
    return m.kf(clip_time(t,duration,loop),first,keys);
}
pub fn crosses(start:f64,end:f64,dt:f64,loop:Bool,duration:f64,cue:f64)->Bool {
    if !loop {return start<=cue && end>cue;}
    let phase=remainder(start,duration);
    return phase<=cue && phase+dt>cue;
}
pub fn crossfade(value:f64,previous:f64,remaining:f64,duration:f64)->f64 {
    let portion=remaining/(if duration==0f64 {1f64} else {duration});
    return m.mix(value,previous,m.ease("smooth",portion));
}
