module StudioAnimationRig;
import "rig.ink" as r;
import "geometry_quaternion.ink" as quat;

// Interleaved binary32 tracks. The first word of each row is a time,
// with ordered timestamps and any number of channels sharing the span.
record KeySpan {index:u32,first:u32,last:u32,amount:f64,}
fn readKey(rows:List<u32>,i:u32)->f64 {
    return f64_from_f32(f32_from_bits(rows.at_or(i,0)));
}
pub fn keySpan(rows:List<u32>,stride:u32,time:f64)->KeySpan {
    let one=KeySpan{index:0,first:0,last:0,amount:0f64};
    if stride==0 || length(rows)<stride {return one;}
    var lo:u32=0;
    var hi:u32=u32_from_f64(f64_div(f64_from_u32(length(rows)-stride),f64_from_u32(stride))).fold(fn(i)=>i,fn(unit)=>0);
    while hi-lo>1 limit 32 {
        let mid=lo+wrapping_shr(hi-lo,1);
        if readKey(rows,mid*stride)<=time {lo=mid;} else {hi=mid;}
    }
    let a=readKey(rows,lo*stride);
    let b=readKey(rows,hi*stride);
    let t=if a<b && !is_nan(time) {r.sat(f64_div(time-a,b-a))} else {0f64};
    return KeySpan{index:lo,first:lo*stride,last:hi*stride,amount:t};
}
pub fn channel(rows:List<u32>,span:KeySpan,offset:u32)->f64 {
    return r.mix(readKey(rows,span.first+offset),readKey(rows,span.last+offset),span.amount);
}
fn single(x:f64)->f64 {return f64_from_f32(f32_from_f64(x));}
// Sampled rotations have already been normalized during export. Align
// antipodal keys before blending and narrow the result at the pose write.
pub fn blendRotation(a:quat.Q,b:quat.Q,amount:f64)->quat.Q {
    let t=r.sat(amount);
    let w=choose(a.x*b.x+a.y*b.y+a.z*b.z+a.w*b.w<0f64,-t,t);
    let k=1f64-t;
    let q=quat.Q{x:a.x*k+b.x*w,y:a.y*k+b.y*w,z:a.z*k+b.z*w,w:a.w*k+b.w*w};
    let size=quat.magnitude(q);
    if size<=0f64 || !is_finite(size) {return quat.id();}
    let u=f64_div(1f64,size);
    return quat.Q{x:single(q.x*u),y:single(q.y*u),z:single(q.z*u),w:single(q.w*u)};
}

pub fn joint(a:r.Matrix,origin:r.Point,position:r.Point)->r.Transform {
    return r.pivot(a,origin,position);
}
pub fn at(t:r.Transform,v:r.Point)->r.Point {return r.place(t,v);}
pub fn child(parent:r.Transform,local:r.Matrix,joint:r.Point)->r.Transform {
    return r.Transform{axes:r.multiply(parent.axes,local),offset:r.place(parent,joint)};
}

record Box {lo:r.Point,hi:r.Point,c:r.Point,n:u32,}
pub fn extent(positions:List<r.Point>)->Box {
    var lo:r.Point=r.point(1e9f64,1e9f64,1e9f64);
    var hi:r.Point=r.point(-1e9f64,-1e9f64,-1e9f64);
    var n:u32=0;
    for p in positions {
        lo=r.point(r.min(lo.x,p.x),r.min(lo.y,p.y),r.min(lo.z,p.z));
        hi=r.point(r.max(hi.x,p.x),r.max(hi.y,p.y),r.max(hi.z,p.z));
        n=n+1;
    }
    return Box{lo:lo,hi:hi,c:r.scale(r.add(lo,hi),0.5f64),n:n};
}

// A compact row contains the centre, six independent entries of its
// symmetric covariance and optionally two tangent vectors for the brush.
// Use the full affine map for centres and only its linear part for tangents.
fn unpack(row:List<f64>,i:u32)->r.Point {
    return r.point(row.at_or(i,0f64),row.at_or(i+1,0f64),row.at_or(i+2,0f64));
}
pub fn carry(t:r.Transform,packed:List<f64>,indices:List<u32>,brush:Bool)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    let stride:u32=if brush {15} else {9};
    for i in indices {
        let k=i*stride;
        let p=r.place(t,unpack(packed,k));
        let a=unpack(packed,k+3);
        let b=unpack(packed,k+6);
        let c=r.axes(a,r.point(a.y,b.x,b.y),r.point(a.z,b.y,b.z));
        let j=t.axes;
        let m=r.multiply(j,c);
        out=out.push(p.x).push(p.y).push(p.z);
        out=out.push(r.dot(m.x,j.x)).push(r.dot(m.x,j.y)).push(r.dot(m.x,j.z));
        out=out.push(r.dot(m.y,j.y)).push(r.dot(m.y,j.z)).push(r.dot(m.z,j.z));
        if brush {
            let u=r.apply(j,unpack(packed,k+9));
            let v=r.apply(j,unpack(packed,k+12));
            out=out.push(u.x).push(u.y).push(u.z).push(v.x).push(v.y).push(v.z);
        }
    }
    return out.freeze();
}
