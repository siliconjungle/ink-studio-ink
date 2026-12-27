module Studio.RigContacts;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

// SlateTravel.paws. Store stance and the start of a swing in the moving
// body's local frame. Horizontal distances use the standing height.
record Anchor {x:f64,z:f64,angle:f64,}
record Foot {at:Anchor,from:Anchor,lift:f64,toe:f64,air:Bool,start:f64,}
record Tracks {feet:List<Foot>,travel:f64,spin:f64,}
record Step {turn:f64,yaw:f64,dx:f64,dz:f64,amount:f64,stride:f64,beat:f64,dt:f64,walking:Bool,}
pub fn blank()->Tracks {return Tracks{feet:[],travel:0f64,spin:0f64};}
pub fn flat()->Foot {
    let p=Anchor{x:0f64,z:0f64,angle:0f64};
    return Foot{at:p,from:p,lift:0f64,toe:0f64,air:false,start:0f64};
}
fn plant(p:Anchor,s:Step)->Anchor {
    let c=m.cos(s.turn);
    let b=m.sin(s.turn);
    let x=m.cos(s.yaw)*s.dx-m.sin(s.yaw)*s.dz;
    let z=m.sin(s.yaw)*s.dx+m.cos(s.yaw)*s.dz;
    return Anchor{x:c*p.x-b*p.z-x,z:c*p.z+b*p.x-z,angle:p.angle-s.turn};
}
fn foot(old:Foot,s:Step,travel:f64,spin:f64,u:f64)->Foot {
    if !s.walking {
        let k=math.exp(-s.dt*15f64);
        let p=old.at;
        return Foot{..old,at:Anchor{x:p.x*k,z:p.z*k,angle:p.angle*k},lift:old.lift*k,toe:old.toe*k,air:false};
    }
    let lead=0.565f64;
    if u<lead {return Foot{..old,at:plant(old.at,s),lift:0f64,toe:0f64,air:false};}
    let start=if old.air {old.start} else {r.max(lead,u-s.amount/s.stride)};
    let from=plant(if old.air {old.from} else {old.at},s);
    let phase=(u-start)/(1f64-start);
    let arc=m.sin(r.pi()*phase);
    let first=if start>lead+0.01f64 {r.min(0.75f64,(1f64-start)*3.92f64)} else {1f64};
    let force=(0.58f64+0.42f64*travel)*first;
    let lift=arc*arc*(1f64+0.25f64*m.cos(r.pi()*phase))*force;
    let toe=arc*(0.14f64+0.42f64*m.cos(r.pi()*phase))*force;
    let advance=0.5f64*lead*s.stride;
    let angle=m.clamp(spin*advance,-0.45f64,0.45f64);
    let ahead=(1f64-u)*s.stride*travel;
    let k=r.smooth(phase);
    let at=Anchor{x:r.mix(from.x,0.5f64*angle*advance*travel,k),z:r.mix(from.z,advance*travel+ahead,k),
        angle:r.mix(from.angle,angle+m.clamp(spin*ahead,-0.29f64,0.29f64),k)};
    return Foot{at:at,from:from,lift:lift,toe:toe,air:true,start:start};
}
pub fn step(old:Tracks,s:Step,delay:f64)->Tracks {
    if s.dt<=0.0001f64 || s.stride<=0f64 {return old;}
    let divisor=r.max(0.000001f64,s.amount);
    let k=1f64-math.exp(-14f64*s.dt);
    let travel=r.mix(old.travel,sqrt(s.dx*s.dx+s.dz*s.dz)/divisor,k);
    let spin=r.mix(old.spin,s.turn/divisor,k);
    var feet:Buffer<Foot>=Buffer.empty();
    var i:u32=0;
    for phase in [s.beat,s.beat+0.5f64,s.beat+delay,s.beat+0.5f64+delay] {
        feet=feet.push(foot(old.feet.at_or(i,flat()),s,travel,spin,phase-floor(phase)));
        i=i+1;
    }
    return Tracks{feet:feet.freeze(),travel:travel,spin:spin};
}
