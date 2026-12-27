module Studio.RigStroke;
import "rig.ink" as r;
import "rig_deform.ink" as rig;
import "js_math.ink" as math;
import "geometry_math.ink" as m;

// A stroke driving an integer harmonic and a rational subharmonic
// repeats after the denominator (in lowest terms) of the latter.
// Keep the packet bounded without resetting the secondary hinge.
pub fn wrap(phase:f64,cycles:u32)->f64 {
    if cycles==0 {return phase;}
    let span=r.tau()*f64_from_u32(cycles);
    return phase-span*floor(phase/span);
}

// A fin is attached to a sampled backbone. Select its parent from the
// authored attachment parameter, independently of the surface station
// where the membrane meets the hull.
pub fn nearest(bones:List<r.Transform>,u:f64)->r.Transform {
    let rest=r.Transform{axes:r.identity(),offset:r.zero()};
    if length(bones)==0 {return rest;}
    let k=floor(r.sat(u)*f64_from_u32(length(bones)-1)+0.5f64);
    return bones.at_or(u32_from_f64(k).fold(fn(i)=>i,fn(unit)=>0),rest);
}
pub fn hinge(bones:List<r.Transform>,u:f64,pin:r.Point,angles:r.Point)->r.Transform {
    return rig.chain(nearest(bones,u),rig.rotateAt(pin,angles));
}

// Scale inside the authored joint frame, then apply gaze in parent
// coordinates. The pivot stays fixed even for a fully closed eyelid.
pub fn orientedScale(pin:r.Point,frame:r.Matrix,size:r.Point,turn:r.Point)->r.Transform {
    let axes=r.multiply(frame,r.diagonal(size.x,size.y,size.z));
    let local=r.multiply(axes,r.transpose(frame));
    let rotation=rig.rotateAt(r.zero(),turn);
    return r.pivot(r.multiply(rotation.axes,local),pin,pin);
}

// Rigid fin socket with local expansion. The parent's transported
// frame carries the pivot as well as the three rotated scale axes.
pub fn sizedHinge(bones:List<r.Transform>,u:f64,pin:r.Point,angles:r.Point,size:r.Point)->r.Transform {
    return rig.chain(nearest(bones,u),rig.sizedAt(pin,pin,angles,size));
}

// Straight bind along -Z with evenly spaced, fixed-length posed
// chords. Every link shares the same stretch and volume correction.
// Carry the untwisted guide forward, then rotate the two radial
// axes and map the rest frame (X, -Z, Y) back to sculpt space.
pub fn backbone(root:r.Transform,y:f64,nose:f64,span:f64,path:List<r.Point>,rings:List<rig.Ring>)->List<r.Transform> {
    if length(path)<2 || span<=0f64 {return [];}
    let step=span/f64_from_u32(length(path)-1);
    let first=r.sub(path.at_or(1,r.zero()),path.at_or(0,r.zero()));
    let stretch=r.min(2.3f64,r.max(0.28f64,r.magnitude(first)/step));
    let radius=math.pow(stretch,-0.36f64);
    var out:Buffer<r.Transform>=Buffer.empty();
    var guide:r.Point=r.point(1f64,0f64,0f64);
    var i:u32=0;
    var previous:r.Point=path.at_or(0,r.zero());
    for p in path {
        let tangent=r.sub(path.at_or(i+1,p),previous);
        let frame=r.transpose(rig.guidedFrame(tangent,guide));
        let ring=rings.at_or(i,rig.Ring{width:1f64,twist:0f64});
        let c=radius*ring.width*r.cos(ring.twist);
        let s=radius*ring.width*r.sin(ring.twist);
        let x=r.sub(r.scale(frame.x,c),r.scale(frame.z,s));
        let up=r.add(r.scale(frame.x,s),r.scale(frame.z,c));
        let axes=r.transpose(r.axes(x,up,r.scale(frame.y,-stretch)));
        let pin=r.point(0f64,y,nose-step*f64_from_u32(i));
        out=out.push(rig.chain(root,r.pivot(axes,pin,p)));
        guide=frame.x;
        previous=p;
        i=i+1;
    }
    return out.freeze();
}

// SlateFormRig.knee clamps the reach triangle. The toe keeps its
// requested position and the shin absorbs any additional extension.
pub fn fixedKnee(hip:r.Point,foot:r.Point,pole:r.Point,upper:f64,lower:f64)->r.Point {
    let delta=r.sub(foot,hip);
    let dir=m.unit(delta);
    let side=r.sub(pole,hip);
    let d=r.max(m.abs(upper-lower)+1e-5f64,r.min(upper+lower-1e-5f64,m.len(delta)));
    let along=(upper*upper-lower*lower+d*d)*0.5f64/d;
    let frame=r.transpose(rig.guidedFrame(dir,r.point(1f64,0f64,0f64)));
    let up=m.norm(m.mad(side,dir,-r.dot(side,dir)),frame.x);
    return m.mad(m.mad(hip,dir,along),up,sqrt(r.max(0f64,upper*upper-along*along)));
}
pub fn guidedLink(a:r.Point,b:r.Point,start:r.Point,end:r.Point,guide:r.Point)->r.Transform {
    let rest=r.sub(b,a);
    let moved=r.sub(end,start);
    let length=m.len(rest);
    if length<1e-9f64 {return r.pivot(r.identity(),a,start);}
    let frame=rig.guidedFrame(moved,guide);
    let size=r.diagonal(1f64,m.len(moved)/length,1f64);
    let bind=r.transpose(rig.guidedFrame(rest,guide));
    return r.pivot(r.multiply(r.multiply(frame,size),bind),a,start);
}

// Resting dihedral of a lateral limb. Both sides report upward tilt
// as positive, so the same stroke can drive a banked pair.
pub fn dihedral(base:r.Point,tip:r.Point)->f64 {
    return m.atan2(tip.y-base.y,m.abs(tip.x-base.x));
}
// Retain the sculpted curve, progressively removing its initial bank
// as the shoulder gives way to the moving blade. The vertical limit
// is in the bind frame, before the carapace or torso rotates.
pub fn feather(base:r.Point,p:r.Point,side:f64,u:f64,slope:f64,lift:f64,sweep:f64,limit:f64)->r.Point {
    let weight=side*r.smooth(3f64*u);
    let axis=rig.rotateAt(base,r.point(0f64,weight*sweep,weight*(lift-slope)));
    let q=r.place(axis,p);
    return r.point(q.x,r.max(limit,q.y),q.z);
}
// Two articulated links and a separately oriented foot. The first
// joint follows its parent. The planted end lives in model space.
pub fn planted(parent:r.Transform,base:r.Point,middle:r.Point,foot:r.Point,
    goal:r.Point,pole:r.Point,guide:r.Point,angles:r.Point)->List<r.Transform> {
    let start=r.place(parent,base);
    let bend=fixedKnee(start,goal,pole,m.dist(middle,base),m.dist(foot,middle));
    return [guidedLink(base,middle,start,bend,guide),guidedLink(middle,foot,bend,goal,guide),
        rig.sizedAt(foot,goal,angles,r.point(1f64,1f64,1f64))];
}

// Each matrix is absolute in the parent's frame. A segment starts at
// the previous segment's transformed endpoint, including its stretch.
// Accumulating rotations instead would double the bend at every joint.
pub fn articulated(parent:r.Transform,rest:List<r.Point>,frames:List<r.Matrix>)->List<r.Transform> {
    if length(rest)!=length(frames) {return [];}
    var out:Buffer<r.Transform>=Buffer.empty();
    var last:r.Transform=r.Transform{axes:r.identity(),offset:r.zero()};
    var i:u32=0;
    for frame in frames {
        let pin=rest.at_or(i,r.zero());
        last=r.pivot(frame,pin,r.place(last,pin));
        out=out.push(rig.chain(parent,last));
        i=i+1;
    }
    return out.freeze();
}

// Walk unit tangents of a guide curve, preserving the requested link
// length. Near the floor the links fan out along the socket's radial
// direction. Use the last constrained height, not the next guide point.
pub fn floorChain(guide:List<r.Point>,radial:r.Point,bed:f64,reach:f64,step:f64)->List<r.Point> {
    if length(guide)<2 || step<=0f64 {return guide;}
    var prev:r.Point=guide.at_or(0,r.zero());
    var at:r.Point=prev;
    var result:Buffer<r.Point>=Buffer.empty();
    result=result.push(at);
    for p in guide.drop(1) {
        let tangent=r.unit(r.sub(p,prev));
        let touch=if reach>0f64 {r.smooth(1f64-(at.y-bed)/reach)} else {0f64};
        let dir=if touch>0f64 {r.unit(m.lerp(tangent,radial,touch))} else {tangent};
        at=r.add(at,r.scale(dir,step));
        result=result.push(at);
        prev=p;
    }
    return result.freeze();
}
