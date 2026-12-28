module Studio.RenderOpticalFrame;

import "js_math.ink" as m;
import "rig.ink" as r;
import "splats_frames.ink" as posed;

// optical-materials.js. The view column holds entries 2, 6 and 10 of
// the camera matrix. Position overrides are indexed by original slot.
record Camera {eye:r.Point,viewZ:r.Point,ortho:Bool,}
record Pose {position:r.Point,normal:Option<r.Point>,}
record Response {opacity:f64,scatter:f64,mirror:f64,}
pub fn fresnel(reflection:f64,cosine:f64)->f64 {
    if reflection==0f64 {return 0f64;}
    let d=1f64-m.min(1f64,m.abs(cosine));
    return reflection+(1f64-reflection)*d*d*d*d*d;
}
fn loss(extinction:f64,depth:f64,scale:f64,intrinsic:f64,cosine:f64)->f64 {
    let path= -extinction*depth*scale/m.max(0.15f64,m.abs(cosine));
    return intrinsic+(1f64-intrinsic)* -m.expm1(path);
}
fn response(rows:List<f32>,at:u32,cosine:f64)->Response {
    let reflection=fresnel(posed.value(rows,at+2),cosine);
    let coefficient=posed.value(rows,at+1);
    let extinction=posed.value(rows,at)+coefficient;
    let intrinsic=posed.value(rows,at+11);
    let through=loss(extinction,posed.value(rows,at+3),posed.value(rows,at+7),intrinsic,cosine);
    let opacity=reflection+(1f64-reflection)*through;
    if opacity==0f64 {return Response{opacity:0f64,scatter:0f64,mirror:0f64};}
    let scattered=if extinction>0f64 {(through-intrinsic)*coefficient/extinction} else {0f64};
    return Response{opacity:opacity,scatter:(1f64-reflection)*(intrinsic+scattered)/opacity,mirror:reflection/opacity};
}
fn angle(camera:Camera,normal:r.Point,position:r.Point)->f64 {
    if camera.ortho {return m.abs(r.dot(normal,camera.viewZ));}
    let delta=r.sub(camera.eye,position);
    let distance=m.hypot_all([delta.x,delta.y,delta.z]);
    return m.abs(r.dot(normal,delta)/(if distance==0f64 {1f64} else {distance}));
}
fn cosine(camera:Camera,pose:Pose,i:u32,positions:Option<List<r.Point>>)->f64 {
    if pose.normal==None {return 1f64;}
    let p=positions.fold(fn(points)=>points.at_or(i,pose.position),fn(unit)=>pose.position);
    return pose.normal.fold(fn(n)=>angle(camera,n,p),fn(unit)=>1f64);
}
fn clear(out:Buffer<f32>,at:u32)->Buffer<f32> {
    return repeat(12,out,fn(k)=>fn(a)=>a.set(at+k,0.0));
}
fn write(rows:List<f32>,at:u32,t:f64,out:Buffer<f32>)->Buffer<f32> {
    let c=response(rows,at,t);
    let head=out.set(at,f32_from_f64(c.opacity)).set(at+1,f32_from_f64(c.scatter))
        .set(at+2,f32_from_f64(c.mirror)).set(at+3,1.0);
    let result=repeat(7,head,fn(k)=>fn(a)=>a.set(at+k+4,rows.at_or(at+k+4,0.0)));
    return result.set(at+11,0.0);
}
fn row(rows:List<f32>,camera:Camera,sample:fn(u32)->Pose,positions:Option<List<r.Point>>,out:Buffer<f32>,i:u32)->Buffer<f32> {
    let at=i*12;
    if posed.value(rows,at+3)==0f64 {return clear(out,at);}
    return write(rows,at,cosine(camera,sample(i),i,positions),out);
}
record Input {valid:Bool,data:List<f32>,slots:u32,}
fn prepare(input:Option<List<f32>>)->Input {
    let rows=input.fold(fn(a)=>a,fn(unit)=>[]);
    let valid=input!=None && rem_or(length(rows),12,0)==0;
    return Input{valid:valid,data:rows,slots:if valid {quot_or(length(rows),12,0)} else {0}};
}
fn target(slots:u32,reuse:Buffer<f32>)->Buffer<f32> {
    let size=slots*12;
    return if reuse.len()==size {reuse} else {buffer_fill(size,0.0)};
}
fn output(valid:Bool,result:Buffer<f32>)->Option<List<f32>> {
    return if valid {Some(result.freeze())} else {None};
}
// KIT.optical.frame
pub fn frame(input:Option<List<f32>>,camera:Camera,sample:fn(u32)->Pose,positions:Option<List<r.Point>>,
             reuse:Buffer<f32>)->Option<List<f32>> {
    let source=prepare(input);
    return output(source.valid,repeat_until(source.slots,target(source.slots,reuse),fn(a)=>false,
        fn(i)=>fn(a)=>row(source.data,camera,sample,positions,a,i)));
}
fn poseAt(world:posed.World,time:f64,i:u32)->Pose {
    let p=posed.sample(world,time,i);
    return Pose{position:p.position,normal:p.normal};
}
pub fn render(world:posed.World,time:f64,input:Option<List<f32>>,camera:Camera,positions:Option<List<r.Point>>,
              reuse:Buffer<f32>)->Option<List<f32>> {
    return frame(input,camera,fn(i)=>poseAt(world,time,i),positions,reuse);
}
