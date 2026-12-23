module StudioAnimationContactSurfaces;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

record Swing {axis:r.Point,radians:f64,}
record Support {active:Bool,rotation:r.Matrix,spent:f64,degrees:f64,}
record Rotation {active:Bool,rotation:r.Matrix,}

pub fn direction(axis:r.Point)->Bool {
    let lengthOfAxis=m.len(axis);
    return is_finite(lengthOfAxis)&&lengthOfAxis>1e-8f64;
}
pub fn normalize(axis:r.Point)->r.Point {return m.unit(axis);}
pub fn hit_valid(distance:f64,limit:f64)->Bool {
    return is_finite(distance)&&distance>=0f64&&distance<=limit+1e-5f64;
}
pub fn outward(normal:r.Point,axis:r.Point)->r.Point {
    let n=m.unit(normal);
    return if r.dot(n,axis)>0f64 {r.scale(n,-1f64)} else {n};
}
pub fn normal(linear:r.Matrix,local:r.Point)->r.Point {
    return m.unit(r.apply(r.transpose(m.inv(linear)),local));
}
pub fn product(a:r.Matrix,b:r.Matrix)->r.Matrix {return r.multiply(a,b);}
pub fn relative(desired:r.Matrix,current:r.Matrix)->r.Matrix {return r.multiply(desired,r.transpose(current));}
fn swing(a:r.Point,b:r.Point,limit:f64)->Swing {
    let axis=r.cross(a,b);
    let angle=math.min(limit,math.atan2(m.len(axis),r.dot(a,b)));
    return Swing{axis:m.norm(axis,m.perp(a)),radians:angle};
}

pub fn pressure(shoulder:r.Point,elbow:r.Point,finger:r.Point,target:r.Point,weight:f64)->f64 {
    let reach=m.dist(shoulder,elbow)+m.dist(elbow,finger);
    return r.smooth((m.dist(shoulder,target)/math.max(reach,1e-8f64)-0.82f64)/0.23f64)*weight;
}
pub fn support(origin:r.Point,shoulder:r.Point,target:r.Point,maximum:f64,weight:f64,force:f64,spent:f64)->Support {
    let a=r.sub(shoulder,origin);
    let b=r.sub(target,origin);
    let skip=Support{active:false,rotation:r.identity(),spent:spent,degrees:0f64};
    if m.len(a)<1e-8f64||m.len(b)<1e-8f64 {return skip;}
    let limit=math.min(maximum*weight*force,maximum-spent);
    if limit<=1e-7f64 {return skip;}
    let delta=swing(m.unit(a),m.unit(b),limit);
    if delta.radians<=1e-7f64 {return skip;}
    return Support{active:true,rotation:m.rot(delta.axis,delta.radians),
        spent:spent+delta.radians,degrees:delta.radians*180f64/r.pi()};
}
pub fn tilt(actual:r.Point,target:r.Point,strength:f64,weight:f64)->r.Matrix {
    let delta=swing(actual,target,r.pi());
    return m.rot(delta.axis,delta.radians*(strength*weight));
}
pub fn wrist(goal:r.Point,tilt:r.Matrix,end:r.Point,pivot:r.Point)->r.Point {
    return r.sub(goal,r.apply(tilt,r.sub(end,pivot)));
}
// A lower segment that is also the effector can only twist around its
// solved length. The projection removes normal components along that axis.
pub fn twist(end:r.Point,pivot:r.Point,actual:r.Point,target:r.Point,strength:f64,weight:f64)->Rotation {
    let along=r.sub(end,pivot);
    if m.len(along)<1e-8f64 {return Rotation{active:true,rotation:tilt(actual,target,strength,weight)};}
    let axis=m.unit(along);
    let a=m.mad(actual,axis,-r.dot(axis,actual));
    let b=m.mad(target,axis,-r.dot(axis,target));
    if m.len(a)<=1e-8f64||m.len(b)<=1e-8f64 {return Rotation{active:false,rotation:r.identity()};}
    let radians=math.atan2(r.dot(r.cross(a,b),axis),r.dot(a,b))*strength*weight;
    return Rotation{active:true,rotation:m.rot(axis,radians)};
}
