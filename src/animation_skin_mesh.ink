module Studio.AnimationSkinMesh;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_noodle.ink" as n;
import "animation_spine_pose.ink" as packed;
import "deform_splats.ink" as d;

// Slate's repeated sections use a 12-float workshop vertex, with
// position at 0 and normal at 5. Retain UVs, grain and material data.
record Mesh {vertices:List<f32>,indices:List<u32>,}
record Ring {distance:f64,p:r.Point,axes:r.Matrix,}
pub fn ring(curve:n.Noodle,distance:f64)->Ring {
    let axis=curve.rest.f;
    let at=r.add(curve.from,r.scale(axis.y,distance));
    let p=n.point(curve,at);
    let right=m.unit(r.sub(n.point(curve,r.add(at,axis.x)),p));
    let back=m.unit(r.sub(n.point(curve,r.add(at,axis.z)),p));
    let up=r.cross(back,right);
    return Ring{distance:distance,p:p,axes:r.transpose(r.axes(right,up,back))};
}
fn vertex(out:Buffer<f32>,row:Ring,a:List<f32>,i:u32)->Buffer<f32> {
    let v=d.read(a,i);
    let normal=r.apply(row.axes,d.read(a,i+5));
    let p=r.add(r.add(row.p,r.scale(r.transpose(row.axes).x,v.x)),r.scale(r.transpose(row.axes).z,v.z));
    let start=out.push(f32_from_f64(p.x)).push(f32_from_f64(p.y)).push(f32_from_f64(p.z));
    let uv=start.push(a.at_or(i+3,0.0)).push(a.at_or(i+4,0.0));
    let lit=uv.push(f32_from_f64(normal.x)).push(f32_from_f64(normal.y)).push(f32_from_f64(normal.z));
    return lit.push(a.at_or(i+8,0.0)).push(a.at_or(i+9,0.0)).push(a.at_or(i+10,0.0)).push(a.at_or(i+11,0.0));
}
fn section(out:Buffer<f32>,curve:n.Noodle,vertices:List<f32>,ids:List<u32>,offset:f64,join:Option<f64>)->Buffer<f32> {
    var values:Buffer<f32>=out;
    var last:Ring=Ring{distance:0f64,p:r.zero(),axes:r.identity()};
    for id in ids {
        let i=id*12;
        let u=f64_from_f32(vertices.at_or(i+1,0.0))+offset;
        let closed=join.fold(fn(limit)=>u>limit,fn(unit)=>false);
        let distance=if closed {0f64} else {u};
        if id==0 || distance!=last.distance {last=ring(curve,distance);}
        values=vertex(values,last,vertices,i);
    }
    return values;
}
// Distances beyond join reuse the start ring, including its orientation.
// Every pass samples rest vertices, so repeated posing cannot drift.
pub fn repeatMesh(curve:n.Noodle,rest:Mesh,offsets:List<f64>,join:Option<f64>)->Result<Mesh,String> {
    let size=length(rest.vertices);
    let count=quot_or(size,12,0);
    if size!=count*12 || !foldl(rest.indices,true,fn(i)=>fn(ok)=>ok && i<count) {return Err("Invalid section mesh");}
    let ids=packed.indices(count);
    var out:Buffer<f32>=Buffer.empty();
    var tri:Buffer<u32>=Buffer.empty();
    var base:u32=0;
    for offset in offsets {
        out=section(out,curve,rest.vertices,ids,offset,join);
        for i in rest.indices {tri=tri.push(i+base);}
        base=base+count;
    }
    return Ok(Mesh{vertices:out.freeze(),indices:tri.freeze()});
}
