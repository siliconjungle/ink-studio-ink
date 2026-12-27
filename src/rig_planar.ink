module Studio.RigPlanar;
import "rig.ink" as r;
import "geometry_math.ink" as m;

// An upright render instance can follow the translation and heading
// of a full skeleton. Preserve the bind scale when reducing the pose.
record Pose {offset:r.Point,yaw:f64,}
pub fn identity()->Pose {return Pose{offset:r.zero(),yaw:0f64};}
pub fn apply(q:Pose,p:r.Point)->r.Point {
    return r.add(r.apply(r.rotate_y(q.yaw),p),q.offset);
}
pub fn pinned(p:r.Point,target:r.Point,yaw:f64)->Pose {
    return Pose{offset:r.sub(target,r.apply(r.rotate_y(yaw),p)),yaw:yaw};
}
// Closest horizontal rotation of a bone's right and forward axes.
// Keep the supplied pivot exact even under bank and pitch.
pub fn upright(bone:r.Transform,pivot:r.Point)->Pose {
    let a=bone.axes;
    let yaw=m.atan2(a.x.z-a.z.x,a.x.x+a.z.z);
    return pinned(pivot,r.place(bone,pivot),yaw);
}
// Centred least-squares alignment of matching stations. Match the mean
// height as well as the projected centre. Coincident points have no yaw.
pub fn fit(rest:List<r.Point>,path:List<r.Point>)->Pose {
    if length(rest)==0 || length(path)!=length(rest) {return identity();}
    let a=centre(rest);
    let b=centre(path);
    var i:u32=0;
    var dot:f64=0f64;
    var turn:f64=0f64;
    for p in rest {
        let v=r.sub(p,a);
        let q=r.sub(path.at_or(i,b),b);
        dot=dot+v.x*q.x+v.z*q.z;
        turn=turn+v.z*q.x-v.x*q.z;
        i=i+1;
    }
    return pinned(a,b,m.atan2(turn,dot));
}
fn centre(path:List<r.Point>)->r.Point {
    var sum:r.Point=r.zero();
    for p in path {sum=r.add(sum,p);}
    return r.scale(sum,1f64/f64_from_u32(length(path)));
}
// SlateShark samples a travelling bend and then restores link lengths
// outwards from the fixed middle vertebra. The next chord is measured
// from the already corrected neighbour, including on the reversed side.
fn linked(prev:r.Point,target:r.Point,size:f64)->r.Point {
    let diff=r.sub(target,prev);
    let axis=if r.dot(diff,diff)<1e-14f64 {r.point(0f64,1f64,0f64)} else {m.unit(diff)};
    return m.mad(prev,axis,size);
}
fn reversed(path:List<r.Point>,pin:u32,size:f64)->List<r.Point> {
    var result:Buffer<r.Point>=Buffer.empty();
    var prev:r.Point=path.at_or(pin,r.zero());
    var i:u32=pin;
    for p in path.take(pin) {
        i=i-1;
        prev=linked(prev,path.at_or(i,p),size);
        result=result.push(prev);
    }
    return result.freeze();
}
pub fn fixedLinks(path:List<r.Point>,pin:u32,size:f64)->List<r.Point> {
    if pin>=length(path) || size<0f64 {return path;}
    let back=reversed(path,pin,size);
    var prev:r.Point=path.at_or(pin,r.zero());
    var out:Buffer<r.Point>=Buffer.empty();
    var i:u32=0;
    for p in path {
        if i<pin {out=out.push(back.at_or(pin-1-i,p));}
        else {
            if i>pin {prev=linked(prev,p,size);}
            out=out.push(prev);
        }
        i=i+1;
    }
    return out.freeze();
}
