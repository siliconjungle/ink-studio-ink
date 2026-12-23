module StudioDiorama;
import "portsky_matrix.ink" as matrix;
import "js_math.ink" as m;
import "portsky_report.ink" as report;

record Frame {basis:List<f64>,scale:f64,offset:List<f64>,}
fn at(v:List<f64>,i:u32)->f64 {return v.at_or(i,0f64);}
fn add(a:List<f64>,b:List<f64>,scale:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(x)=>x+at(b,i)*scale);
}
pub fn valid(translation:List<f64>,rotation:List<f64>,scale:f64,pivot:List<f64>)->Bool {
    return scale>=0.02f64&&scale<=20f64&&finite3(translation)&&finite3(rotation)&&finite3(pivot);
}
fn finite3(v:List<f64>)->Bool {
    return length(v)==3&&is_finite(at(v,0))&&is_finite(at(v,1))&&is_finite(at(v,2));
}
pub fn authored(t:List<f64>,angles:List<f64>,scale:f64,pivot:List<f64>)->Frame {
    let identity=[1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64];
    let yaw=matrix.mul(identity,matrix.rot([0f64,1f64,0f64],at(angles,0)));
    let pitch=matrix.mul(yaw,matrix.rot([1f64,0f64,0f64],at(angles,1)));
    let basis=matrix.mul(pitch,matrix.rot([0f64,0f64,1f64],at(angles,2)));
    let offset=add(add(pivot,t,1f64),matrix.app(basis,pivot),-scale);
    return Frame{basis:basis,scale:scale,offset:offset};
}
pub fn reflection(origin:List<f64>,normal:List<f64>)->Frame {
    let x=at(normal,0);
    let y=at(normal,1);
    let z=at(normal,2);
    let basis=[1f64-2f64*x*x,0f64-2f64*x*y,0f64-2f64*x*z,0f64-2f64*y*x,1f64-2f64*y*y,
        0f64-2f64*y*z,0f64-2f64*z*x,0f64-2f64*z*y,1f64-2f64*z*z];
    let scale=2f64*(at(origin,0)*x+at(origin,1)*y+at(origin,2)*z);
    return Frame{basis:basis,scale:1f64,offset:normal.map(fn(v)=>v*scale)};
}
pub fn inverse(f:Frame)->Frame {
    let basis=matrix.tr(f.basis);
    let scale=1f64/f.scale;
    return Frame{basis:basis,scale:scale,offset:matrix.app(basis,f.offset).map(fn(v)=>v*(-scale))};
}
pub fn compose(outer:Frame,inner:Frame)->Frame {
    return Frame{basis:matrix.mul(outer.basis,inner.basis),scale:outer.scale*inner.scale,offset:point(outer,inner.offset)};
}
pub fn direction(basis:List<f64>,d:List<f64>)->List<f64> {return matrix.app(basis,d);}
pub fn point(f:Frame,p:List<f64>)->List<f64> {return add(f.offset,direction(f.basis,p),f.scale);}
pub fn scaled(basis:List<f64>,scale:f64)->List<f64> {return basis.map(fn(x)=>x*scale);}
fn clean(x:f64)->f64 {return if x==0f64 {0f64} else {x};}
record Authored {translation:List<f64>,rotation:List<f64>,scale:f64,pivot:List<f64>,}
pub fn transform(f:Frame)->Authored {
    let b=f.basis;
    let level=m.hypot_all([at(b,2),at(b,8)]);
    let pitch=m.atan2(-at(b,5),level);
    let yaw=if level>1e-8f64 {m.atan2(at(b,2),at(b,8))} else {m.atan2(-at(b,6),at(b,0))};
    let roll=if level>1e-8f64 {m.atan2(at(b,3),at(b,4))} else {0f64};
    return Authored{translation:f.offset.map(fn(x)=>clean(x)),rotation:[clean(yaw),clean(pitch),clean(roll)],scale:f.scale,pivot:[0f64,0f64,0f64]};
}
pub fn nonsingular(b:List<f64>)->Bool {
    var size:f64=0f64;
    for x in b {size=m.max(size,m.abs(x));}
    let divisor=size;
    return divisor>0f64&&m.abs(matrix.det(b.map(fn(v)=>v/divisor)))>1e-12f64;
}

pub fn reportLine(level:String,path:String,problem:String,hint:String)->String {
    return report.reportRow(report.Shape_reportRow_0{level:level,path:path,problem:problem,hint:hint});
}
record Operand {name:String,solid:Bool,}
pub fn operands(fields:List<Operand>)->List<String> {
    return fields.filter(fn(f)=>f.solid).map(fn(f)=>f.name);
}
pub fn descend(hasShape:Bool,activeOnly:Bool,disabled:Bool)->Bool {
    return hasShape&&(!activeOnly||!disabled);
}
// A value index is an ABI handle. Keep the last value of each enumerable key
// in source order without serializing arbitrary Studio objects through Ink.
pub fn merge(slots:List<u32>,size:u32)->List<u32> {
    var output:Buffer<u32>=buffer_fill(size,0);
    var i:u32=0;
    for slot in slots {
        output=output.set(slot,i);
        i=i+1;
    }
    return output.freeze();
}
pub fn paletteSource(own:Bool,scene:Bool)->u32 {return if scene {2} else {if own {1} else {0}};}
