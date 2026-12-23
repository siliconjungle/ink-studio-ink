module StudioAnimationContacts;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_number.ink" as number;
import "js_math.ink" as math;
import "animation_deform.ink" as deform;
import "animation_raised.ink" as raised;

record Frame {position:r.Point,rotation:r.Matrix,}
record Socket {valid:Bool,rotation:r.Matrix,}
record Span {enabled:Bool,start:f64,end:f64,fadeIn:f64,fadeOut:f64,weight:f64,}
record Transfer {reachStart:f64,time:f64,settleEnd:f64,}
record Delta {axis:r.Point,angle:f64,}
record Focus {start:f64,end:f64,duration:f64,}
record Evidence {miss:f64,goalMiss:f64,status:String,}
fn east()->r.Point {return r.point(1f64,0f64,0f64);}
fn up()->r.Point {return r.point(0f64,1f64,0f64);}
pub fn clamp_time(time:f64,duration:f64)->f64 {return m.clamp(time,0f64,duration);}
pub fn valid_range(span:Span,duration:f64)->Bool {
    return span.start>=0f64&&span.end<=duration&&span.end>span.start&&span.fadeIn>=0f64&&span.fadeOut>=0f64&&
        span.fadeIn+span.fadeOut<=span.end-span.start+1e-10f64&&raised.contact_weight(span.weight);
}
pub fn strength(time:f64,span:Span)->f64 {
    if !span.enabled||time<span.start||time>span.end {return 0f64;}
    let enter=if span.fadeIn>0f64 {r.smooth((time-span.start)/span.fadeIn)} else {1f64};
    let leave=if span.fadeOut>0f64 {r.smooth((span.end-time)/span.fadeOut)} else {1f64};
    return span.weight*enter*leave;
}
pub fn limit(degrees:f64)->f64 {return degrees*r.pi()/180f64;}
pub fn mount(position:r.Point,rotation:r.Point)->Frame {
    return Frame{position:position,rotation:deform.euler(rotation)};
}
pub fn basis(linear:r.Matrix)->r.Matrix {
    let columns=r.transpose(linear);
    let x=m.norm(columns.x,east());
    let y=m.norm(m.mad(columns.y,x,-r.dot(x,columns.y)),m.perp(x));
    return m.cols(x,y,r.cross(x,y));
}
pub fn socket(direction:r.Point,tangent:r.Point,provided:Bool)->Socket {
    let y=m.unit(direction);
    let defaultAxis=if math.abs(y.x)<0.9f64 {east()} else {r.point(0f64,0f64,1f64)};
    let along=if provided {tangent} else {defaultAxis};
    let orthogonal=m.mad(along,y,-r.dot(along,y));
    let x=m.unit(orthogonal);
    return Socket{valid:m.len(orthogonal)>=1e-8f64,rotation:m.cols(x,y,r.cross(x,y))};
}
pub fn socket_frame(position:r.Point,linear:r.Matrix,rotation:r.Matrix)->Frame {
    return Frame{position:position,rotation:r.multiply(basis(linear),rotation)};
}
pub fn socket_normal(frame:Frame)->r.Point {return r.apply(frame.rotation,up());}
pub fn offset(world:r.Point,pivot:r.Point)->r.Point {return r.sub(world,pivot);}
pub fn goal(start:r.Point,end:r.Point,weight:f64)->r.Point {return m.lerp(start,end,weight);}
pub fn distance(start:r.Point,end:r.Point)->f64 {return m.dist(start,end);}
pub fn centered(mount:Frame)->Bool {return m.len(mount.position)<=1e-8f64;}
pub fn compose(parent:Frame,local:Frame)->Frame {
    return Frame{position:r.add(parent.position,r.apply(parent.rotation,local.position)),
        rotation:r.multiply(parent.rotation,local.rotation)};
}
pub fn relative(parent:Frame,world:Frame)->Frame {
    let inverse=r.transpose(parent.rotation);
    return Frame{position:r.apply(inverse,r.sub(world.position,parent.position)),rotation:r.multiply(inverse,world.rotation)};
}
pub fn delta(offset:Frame,mount:Frame)->Delta {
    let angle=m.axisAngle(r.multiply(offset.rotation,r.transpose(mount.rotation)));
    return Delta{axis:angle.axis,angle:angle.angle};
}
// Return one-based indices. Zero is the mount preceding the first key.
pub fn before(time:f64,times:List<f64>,limit:u32)->u32 {
    var i:u32=0;
    var found:u32=0;
    for at in times {
        if i<limit&&time>=at {found=i+1;}
        i=i+1;
    }
    return found;
}
pub fn schedule(previous:f64,time:f64,next:f64,reach:Bool,distance:f64,height:f64,lead:f64,settle:f64)->Transfer {
    let duration=if is_nan(lead) {m.clamp(0.12f64+distance/(height*1.6f64),0.16f64,0.68f64)} else {lead};
    let start=math.max(previous,time-(if reach {duration} else {0f64}));
    let length=if is_nan(settle) {m.clamp((time-start)*0.5f64,0.1f64,0.28f64)} else {settle};
    return Transfer{reachStart:start,time:time,settleEnd:math.min(next,time+length)};
}
pub fn reach(time:f64,key:Transfer)->f64 {
    if time<key.reachStart||time>key.settleEnd {return 0f64;}
    if time==key.time {return 1f64;}
    if time<key.time {return r.smooth((time-key.reachStart)/(key.time-key.reachStart));}
    return 1f64-r.smooth((time-key.time)/(key.settleEnd-key.time));
}
pub fn attachment(time:f64,key:Transfer,parent:Frame,mount:Frame,offset:Frame,delta:Delta)->Frame {
    if time>=key.settleEnd&&time>key.time {return compose(parent,mount);}
    let t=if key.settleEnd>key.time {r.smooth((time-key.time)/(key.settleEnd-key.time))} else {0f64};
    let rotation=if t==0f64 {offset.rotation}
        else {r.multiply(m.rot(delta.axis,delta.angle*(1f64-t)),mount.rotation)};
    return compose(parent,Frame{position:m.lerp(offset.position,mount.position,t),rotation:rotation});
}
pub fn status(miss:f64,height:f64)->String {
    return if miss>math.max(1e-6f64,height*0.002f64) {"out-of-range"} else {"reached"};
}
pub fn evidence(position:r.Point,target:r.Point,goal:r.Point,height:f64)->Evidence {
    let miss=m.dist(position,goal);
    return Evidence{miss:m.dist(position,target),goalMiss:miss,status:status(miss,height)};
}
pub fn normal_error(actual:r.Point,desired:r.Point)->f64 {
    return math.acos(m.clamp(r.dot(actual,desired),-1f64,1f64))*180f64/r.pi();
}
pub fn focus(key:Transfer,duration:f64)->Focus {
    let start=math.max(0f64,key.reachStart-0.12f64);
    let end=math.min(duration,key.settleEnd+0.12f64);
    return Focus{start:start,end:end,duration:end-start};
}
pub fn focus_time(elapsed:f64,start:f64,duration:f64)->f64 {
    let offset=number.remainder(elapsed,duration);
    return start+(if offset<0f64 {offset+duration} else {offset});
}
