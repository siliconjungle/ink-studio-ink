module Studio.RigStroke;
import "rig.ink" as r;
import "rig_deform.ink" as rig;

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
