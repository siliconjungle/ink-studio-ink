module Studio.DeformSplats;

import "animation_deform.ink" as deform;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "splats_frames.ink" as splats;

// A world splat occupies 16 floats. The centre and the two triples
// encoding its symmetric covariance start at offsets 0, 4 and 8.
// A separate brush layout can cover a prefix of the world. Empty frames
// and empty dirty rows mean that the corresponding channel is absent.
record World {data:List<f32>,frames:List<f32>,rows:List<u32>,}
record Rest {data:List<f32>,frames:List<f32>,}
fn valid(world:World,ids:List<u32>)->Bool {
    let count=wrapping_shr(length(world.data),4);
    return (length(world.data) & 15)==0 && rem_or(length(world.frames),6,0)==0 &&
        quot_or(length(world.frames),6,0)<=count && foldl(ids,true,fn(i)=>fn(ok)=>ok && i<count);
}
fn append(out:Buffer<f32>,a:List<f32>,i:u32)->Buffer<f32> {
    return out.push(a.at_or(i,0.0)).push(a.at_or(i+1,0.0)).push(a.at_or(i+2,0.0));
}
// Capture the selection in its supplied order, preserving a pair of
// zero axes when an ID lies outside an existing brush layout.
// KIT.deform.rest
pub fn rest(world:World,ids:List<u32>)->Result<Rest,String> {
    if !valid(world,ids) {return Err("Expected complete splat rows and in-range IDs");}
    var data:Buffer<f32>=Buffer.empty();
    var frames:Buffer<f32>=Buffer.empty();
    for i in ids {
        let k=i*16;
        data=append(append(append(data,world.data,k),world.data,k+4),world.data,k+8);
        if length(world.frames)>0 {
            frames=append(append(frames,world.frames,i*6),world.frames,i*6+3);
        }
    }
    return Ok(Rest{data:data.freeze(),frames:frames.freeze()});
}

fn around(p:r.Point,h:f64)->List<r.Point> {
    let x=r.point(h,0f64,0f64);
    let y=r.point(0f64,h,0f64);
    let z=r.point(0f64,0f64,h);
    return [r.add(p,x),r.sub(p,x),r.add(p,y),r.sub(p,y),r.add(p,z),r.sub(p,z)];
}
fn differences(a:List<r.Point>,h:f64)->r.Matrix {
    let p=r.zero();
    return deform.jacobian(a.at_or(0,p),a.at_or(1,p),a.at_or(2,p),a.at_or(3,p),a.at_or(4,p),a.at_or(5,p),h);
}
// Differentiate in rest space. Samples across a band or a clamp must
// use the actual point map on both sides of that boundary.
// KIT.deform.jac
pub fn jac(map:fn(r.Point)->r.Point,p:r.Point,epsilon:f64)->r.Matrix {
    let h=if epsilon==0f64 {0.001f64} else {epsilon};
    return differences(around(p,h).map(map),h);
}
fn read(a:List<f32>,i:u32)->r.Point {
    return r.point(f64_from_f32(a.at_or(i,0.0)),f64_from_f32(a.at_or(i+1,0.0)),f64_from_f32(a.at_or(i+2,0.0)));
}
fn put(out:Buffer<f32>,i:u32,p:r.Point)->Buffer<f32> {
    return out.set(i,f32_from_f64(p.x)).set(i+1,f32_from_f64(p.y)).set(i+2,f32_from_f64(p.z));
}
fn finite(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn validAxis(p:r.Point)->Bool {
    return finite(p) && m.abs(p.x)<=1e6f64 && m.abs(p.y)<=1e6f64 && m.abs(p.z)<=1e6f64;
}
// Only the upper triangle of J S J' is stored. Its six values are
// rounded once on the way back to the render buffer.
fn carry(out:Buffer<f32>,q:u32,a:List<f32>,k:u32,j:r.Matrix)->Buffer<f32> {
    let c=splats.symmetric(read(a,k+3),read(a,k+6));
    let t=r.multiply(j,c);
    let top=r.point(r.dot(t.x,j.x),r.dot(t.x,j.y),r.dot(t.x,j.z));
    let bottom=r.point(r.dot(t.y,j.y),r.dot(t.y,j.z),r.dot(t.z,j.z));
    return put(put(out,q+4,top),q+8,bottom);
}
record Sample {point:r.Point,axes:r.Matrix,}
record Output {data:Buffer<f32>,frames:Buffer<f32>,rows:Buffer<u32>,index:u32,goodMatrix:Bool,goodFrame:Bool,}
fn writeOne(id:u32,s:Sample,source:Rest,shape:Bool,brushes:u32,rowCount:u32,out:Output)->Output {
    let row=wrapping_shr(id,9);
    let rows=if row<rowCount {out.rows.set(row,1)} else {out.rows};
    let q=id*16;
    let moved=put(out.data,q,s.point);
    let j=s.axes;
    let good=out.goodMatrix && (!shape || (finite(j.x) && finite(j.y) && finite(j.z)));
    let data=if shape {carry(moved,q,source.data,out.index*9,j)} else {moved};
    if !shape || id>=brushes {
        return Output{data:data,rows:rows,frames:out.frames,index:out.index+1,goodMatrix:good,goodFrame:out.goodFrame};
    }
    let u=r.apply(j,read(source.frames,out.index*6));
    let v=r.apply(j,read(source.frames,out.index*6+3));
    let frame=put(put(out.frames,id*6,u),id*6+3,v);
    return Output{data:data,rows:rows,frames:frame,index:out.index+1,goodMatrix:good,
        goodFrame:out.goodFrame && validAxis(m.f32Point(u)) && validAxis(m.f32Point(v))};
}
fn write(world:World,ids:List<u32>,source:Rest,samples:List<Sample>,shape:Bool)->Result<World,String> {
    let brushes=if length(source.frames)>0 {quot_or(length(world.frames),6,0)} else {0};
    let blank=Sample{point:r.zero(),axes:r.identity()};
    let start=Output{data:buffer(world.data),frames:buffer(world.frames),rows:buffer(world.rows),
        index:0,goodMatrix:true,goodFrame:true};
    let b=foldl(ids,start,fn(i)=>fn(out)=>writeOne(i,samples.at_or(out.index,blank),source,shape,brushes,length(world.rows),out));
    if !b.goodMatrix {return Err("A deformation Jacobian must contain nine finite values");}
    if !b.goodFrame {return Err("Splat footprint: frames need six finite world-space axis components per row");}
    return Ok(World{data:b.data.freeze(),frames:b.frames.freeze(),rows:b.rows.freeze()});
}
fn matches(world:World,ids:List<u32>,source:Rest)->Bool {
    return valid(world,ids) && length(source.data)==length(ids)*9 &&
        (length(source.frames)==0 || length(source.frames)==length(ids)*6);
}
fn points(ids:List<u32>,source:Rest)->List<r.Point> {
    return ids.map_indexed(fn(i)=>fn(id)=>read(source.data,i*9));
}
// A map that knows its own derivative can supply it directly. The
// matrix type fixes the dimensions. Reject non-finite coefficients.
pub fn applyWith(world:World,ids:List<u32>,source:Rest,map:fn(r.Point)->r.Point,
    derivative:fn(r.Point)->r.Matrix)->Result<World,String> {
    if !matches(world,ids,source) {return Err("Expected one rest splat per destination ID");}
    let samples=points(ids,source).map(fn(p)=>Sample{point:map(p),axes:derivative(p)});
    return write(world,ids,source,samples,true);
}
// KIT.deform.apply
pub fn apply(world:World,ids:List<u32>,source:Rest,map:fn(r.Point)->r.Point,shape:Bool)->Result<World,String> {
    if !matches(world,ids,source) {return Err("Expected one rest splat per destination ID");}
    let samples=points(ids,source).map(fn(p)=>Sample{point:map(p),
        axes:if shape {differences(around(p,0.001f64).map(map),0.001f64)} else {r.identity()}});
    return write(world,ids,source,samples,shape);
}
