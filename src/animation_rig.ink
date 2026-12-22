module StudioAnimationRig;
import "rig.ink" as r;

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
