module StudioLensDirector;
import "js_math.ink" as m;
import "rig.ink" as r;

record Relative {distance:f64,level:f64,yaw:f64,pitch:f64,}
pub fn relative(eye:r.Point,target:r.Point)->Relative {
    let v=r.sub(eye,target);
    let level=m.hypot_all([v.x,v.z]);
    return Relative {distance:m.hypot_all([v.x,v.y,v.z]),level:level,yaw:m.atan2(v.x,v.z),pitch:m.atan2(v.y,level)};
}
pub fn height(distance:f64,fov:f64)->f64 {return distance*m.tan(fov/2f64);}
pub fn focal(height:f64,distance:f64)->f64 {return 2f64*m.atan(height/(2f64*distance));}
pub fn distance(height:f64,fov:f64)->f64 {return height/(2f64*m.tan(fov/2f64));}
pub fn breathe(fov:f64,amount:f64,reference:f64,focus:f64)->f64 {
    let gain=m.max(0.25f64,m.min(4f64,1f64+amount*(reference/focus-1f64)));
    return 2f64*m.atan(m.tan(fov/2f64)/gain);
}
pub fn position(origin:r.Point,axis:r.Point,distance:f64)->r.Point {return r.add(origin,r.scale(axis,distance));}
record Arm {yaw:f64,axis:r.Point,origin:r.Point,length:f64,stop:f64,}
pub fn arm(target:r.Point,yaw:f64,pitch:f64,turn:f64,start:f64,dist:f64,radius:f64)->Arm {
    let candidate=yaw+turn;
    let axis=r.point(m.sin(candidate)*m.cos(pitch),m.sin(pitch),m.cos(candidate)*m.cos(pitch));
    let size=m.max(0f64,dist-start);
    return Arm {yaw:candidate,axis:axis,origin:position(target,axis,m.min(start,dist)),length:size,stop:size+radius};
}
pub fn advance(length:f64,available:f64,room:f64)->f64 {return m.min(length,available+room);}
pub fn clearance(length:f64,hit:f64,radius:f64)->f64 {return m.min(length,m.max(0f64,hit-radius));}
record Resolved {dist:f64,fov:f64,yaw:f64,available:f64,shortened:Bool,occluded:Bool,}
pub fn resolve(start:f64,requested:f64,best:f64,minimum:f64,orbit:f64,yaw:f64,turn:f64,fov:f64)->Resolved {
    let free=m.min(start,requested)+best;
    let chosen=m.max(m.min(requested,m.max(minimum,orbit)),free);
    return Resolved {dist:chosen,fov:2f64*m.atan(height(requested,fov)/chosen),yaw:yaw+turn,
        available:free,shortened:chosen<requested-1e-8f64,occluded:free<chosen-1e-8f64};
}
record Shot {time:f64,blend:f64,projectionAt:f64,rail:f64,motion:f64,focus:f64,}
pub fn duration(sequence:List<Shot>)->f64 {
    var end:f64=0f64;
    for shot in sequence {
        let span=m.max(m.max(shot.blend,shot.rail),m.max(shot.motion,shot.focus));
        end=m.max(end,shot.time+span);
    }
    return end;
}
record Timing {index:u32,dest:f64,blend:Bool,phase:f64,prior:f64,incoming:Bool,}
pub fn timing(sequence:List<Shot>,time:f64,override:Bool)->Timing {
    var i:u32=0;
    var index:u32=0;
    for shot in sequence {
        if shot.time<=time {index=i;}
        i=i+1;
    }
    let zero=Shot {time:0f64,blend:0f64,projectionAt:0f64,rail:0f64,motion:0f64,focus:0f64};
    let current=sequence.at_or(index,zero);
    let prior=sequence.at_or(index-1,zero);
    let elapsed=time-current.time;
    let blend= !override && current.blend>0f64 && time<current.time+current.blend;
    return Timing {index:index,dest:if override {time} else {elapsed},blend:blend,prior:time-prior.time,
        phase:if blend {elapsed/current.blend} else {0f64},incoming:time>=current.time+current.blend*current.projectionAt};
}
