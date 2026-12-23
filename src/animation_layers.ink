module StudioAnimationLayers;
import "geometry_math.ink" as math;
import "animation_deform.ink" as deform;
import "js_number.ink" as number;
import "rig.ink" as r;

record Interval {start:f64,stop:f64,first:f64,last:f64,speed:f64,auto:Bool,loop:Bool,}
record Rotation {angles:r.Point,useAngles:Bool,turn:r.Matrix,useTurn:Bool,single:Bool,}
record Blend {valid:Bool,angles:r.Point,}
pub fn valid(row:Interval,duration:f64,lengthOfSource:f64)->Bool {
    let window=row.start>=0f64&&row.stop<=duration&&row.start<row.stop;
    let segment=row.first>=0f64&&row.last<=lengthOfSource&&row.first<row.last;
    return window&&segment&&(row.auto||(row.speed>0f64&&is_finite((row.stop-row.start)*row.speed)));
}
pub fn active(row:Interval,time:f64,enabled:Bool)->Bool {
    return enabled&&time>=row.start&&time<=row.stop;
}
pub fn source_time(row:Interval,time:f64)->f64 {
    if row.auto&&time==row.stop {return if row.loop {row.first} else {row.last};}
    let span=row.last-row.first;
    let rate=if row.auto {span/(row.stop-row.start)} else {row.speed};
    let offset=(time-row.start)*rate;
    let phase=if row.loop {number.remainder(offset,span)} else {math.clamp(offset,0f64,span)};
    return row.first+phase;
}
pub fn scalar(a:f64,b:f64,w:f64)->f64 {return r.mix(a,b,w);}
pub fn position(a:r.Point,b:r.Point,w:f64)->r.Point {return math.lerp(a,b,w);}
pub fn visible(weight:f64)->Bool {return weight>=0.5f64;}
fn orientation(x:Rotation)->r.Matrix {
    let turn=if !x.useTurn {math.id()} else {if x.single {math.polar32(x.turn)} else {math.polar(x.turn)}};
    let angle=if x.useAngles {deform.euler(x.angles)} else {math.id()};
    return math.multiply(turn,angle);
}
pub fn rotation(a:Rotation,b:Rotation,w:f64)->Blend {
    if (a.useTurn&&math.det(a.turn)<=1e-8f64)||(b.useTurn&&math.det(b.turn)<=1e-8f64) {
        return Blend{valid:false,angles:a.angles};
    }
    let base=orientation(a);
    let relative=math.multiply(orientation(b),math.tr(base));
    let step=math.axisAngle(relative);
    let target=math.multiply(math.rot(step.axis,step.angle*w),base);
    let hint=if a.useAngles {a.angles} else {b.angles};
    return Blend{valid:true,angles:deform.angles(target,hint,a.useAngles||b.useAngles)};
}
