module StudioAnimationCorrectives;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_raised.ink" as raised;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Driver {pose:r.Matrix,at:r.Matrix,radius:f64,}
record Stroke {at:r.Point,move:r.Point,radius:f64,}
record Field {touched:Bool,delta:r.Point,change:r.Matrix,}
record Skin {p:r.Point,primary:r.Transform,secondary:r.Transform,blend:f64,}
record Capture {status:u32,delta:r.Point,gradient:r.Matrix,}
record Edit {slot:u32,delta:r.Point,gradient:r.Matrix,}
record Sample {skin:Skin,edits:List<Edit>,}
record Pair {first:r.Transform,second:r.Transform,}

fn near(a:r.Point,b:r.Point)->Bool {
    return math.abs(a.x-b.x)<0.001f64&&math.abs(a.y-b.y)<0.001f64&&math.abs(a.z-b.z)<0.001f64;
}
pub fn rotation(a:r.Matrix)->Bool {
    if math.abs(m.det(a)-1f64)>0.001f64 {return false;}
    let gram=r.multiply(r.transpose(a),a);
    let eye=r.identity();
    return near(gram.x,eye.x)&&near(gram.y,eye.y)&&near(gram.z,eye.z);
}
pub fn driver(a:r.Matrix)->r.Matrix {return m.polar(a);}
fn trace_row(sum:f64,a:r.Point,b:r.Point)->f64 {return sum+a.x*b.x+a.y*b.y+a.z*b.z;}
fn angle(a:r.Matrix,b:r.Matrix)->f64 {
    let first=trace_row(0f64,a.x,b.x);
    let dot=trace_row(trace_row(first,a.y,b.y),a.z,b.z);
    return math.acos(m.clamp((dot-1f64)*0.5f64,-1f64,1f64));
}
pub fn weight(joints:List<Driver>)->f64 {
    var d:f64=0f64;
    for row in joints {
        let v=angle(row.pose,row.at)/raised.corrective_scale(row.radius);
        d=d+v*v;
    }
    let t=1f64-math.min(1f64,sqrt(d));
    return t*t*(3f64-2f64*t);
}
pub fn stroke(move:r.Point,radius:f64)->Bool {
    return radius>=0.0001f64&&radius<=100f64&&m.len(move)<=radius;
}
fn accumulate(a:r.Matrix,b:r.Matrix,k:f64)->r.Matrix {
    return r.axes(m.mad(a.x,b.x,k),m.mad(a.y,b.y,k),m.mad(a.z,b.z,k));
}
fn zero()->r.Matrix {return r.axes(r.zero(),r.zero(),r.zero());}
pub fn sculpt(at:r.Point,strokes:List<Stroke>)->Field {
    var delta:r.Point=r.zero();
    var change:r.Matrix=zero();
    var touched:Bool=false;
    for s in strokes {
        let d=r.sub(at,s.at);
        let r2=s.radius*s.radius;
        let inside=1f64-r.dot(d,d)/r2;
        let move=s.move;
        if !(inside<=0f64)&&(number.truthy(move.x)||number.truthy(move.y)||number.truthy(move.z)) {
            touched=true;
            let slope=-4f64*inside/r2;
            delta=m.mad(delta,move,inside*inside);
            change=r.axes(m.mad(change.x,d,move.x*slope),m.mad(change.y,d,move.y*slope),m.mad(change.z,d,move.z*slope));
        }
    }
    return Field{touched:touched,delta:delta,change:change};
}
pub fn skinned(flags:f64)->Bool {
    let kind=number.remainder(number.round(flags),16f64);
    return kind==12f64||kind==13f64;
}
pub fn mask(flags:List<f64>)->List<Bool> {return flags.map(fn(flag)=>skinned(flag));}
fn invertible(a:r.Matrix)->Bool {return math.abs(m.det(a))>1e-9f64;}
fn position(s:Skin)->r.Point {
    let first=r.place(s.primary,s.p);
    return if number.truthy(s.blend) {m.lerp(first,r.place(s.secondary,s.p),s.blend)} else {first};
}
fn capture(s:Skin,strokes:List<Stroke>)->Capture {
    let field=sculpt(position(s),strokes);
    let a=s.primary.axes;
    if !field.touched {return Capture{status:0,delta:r.zero(),gradient:zero()};}
    if !invertible(a) {return Capture{status:2,delta:r.zero(),gradient:zero()};}
    if !(m.det(accumulate(r.identity(),field.change,1f64))>1e-4f64) {
        return Capture{status:3,delta:r.zero(),gradient:zero()};
    }
    let inverse=m.inv(a);
    return Capture{status:1,delta:r.apply(inverse,field.delta),gradient:r.multiply(inverse,r.multiply(field.change,a))};
}
pub fn capture_rows(items:List<Skin>,strokes:List<Stroke>)->List<Capture> {
    return items.map(fn(s)=>capture(s,strokes));
}
fn warp(src:r.Transform,axes:r.Matrix,p:r.Point,shift:r.Point)->r.Transform {
    let moved=r.add(r.add(src.offset,shift),r.apply(src.axes,p));
    return r.Transform{axes:axes,offset:r.sub(moved,r.apply(axes,p))};
}
// Accumulate in authored layer order. A combined fold discards gradient
// only, preserving the positional sculpt on both bones of a blended row.
fn apply(sample:Sample,weights:List<f64>)->Pair {
    let s=sample.skin;
    let a=s.primary.axes;
    var total:f64=0f64;
    var change:r.Matrix=zero();
    var delta:r.Point=r.zero();
    for edit in sample.edits {
        let w=weights.at_or(edit.slot,0f64);
        if number.truthy(w) {
            total=total+w;
            delta=m.mad(delta,edit.delta,w);
            change=accumulate(change,edit.gradient,w);
        }
    }
    if !number.truthy(total)||!invertible(a) {return Pair{first:s.primary,second:s.secondary};}
    let gain=1f64/math.max(1f64,total);
    let jac=accumulate(r.identity(),change,gain);
    let first=r.multiply(a,if m.det(jac)<=1e-4f64 {r.identity()} else {jac});
    let shift=r.apply(a,r.scale(delta,gain));
    let output=warp(s.primary,first,s.p,shift);
    if !number.truthy(s.blend) {return Pair{first:output,second:s.secondary};}
    let second=r.multiply(r.multiply(first,m.inv(a)),s.secondary.axes);
    return Pair{first:output,second:warp(s.secondary,second,s.p,shift)};
}
pub fn apply_rows(items:List<Sample>,weights:List<f64>)->List<Pair> {
    return items.map(fn(sample)=>apply(sample,weights));
}
