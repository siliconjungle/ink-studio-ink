module StudioGeometryQuaternion;

import "rig.ink" as r;
import "geometry_math.ink" as m;

// Unit rotations use vector-first components. Align each control with its
// neighbour on the unit sphere to select the short path across a sign flip.
record Q { x:f64,y:f64,z:f64,w:f64, }
fn quat(x:f64,y:f64,z:f64,w:f64)->Q { return Q{x:x,y:y,z:z,w:w}; }
fn point(q:Q)->r.Point { return r.point(q.x,q.y,q.z); }
fn extend(v:r.Point,w:f64)->Q { return quat(v.x,v.y,v.z,w); }
pub fn id()->Q { return quat(0f64,0f64,0f64,1f64); }
fn dot(a:Q,b:Q)->f64 { return a.x*b.x+a.y*b.y+a.z*b.z+a.w*b.w; }
fn divide(q:Q,k:f64)->Q { return quat(q.x/k,q.y/k,q.z/k,q.w/k); }
pub fn magnitude(q:Q)->f64 {
    let top=r.max(m.largest(point(q)),m.abs(q.w));
    if top==0f64 { return 0f64; }
    let small=divide(q,top);
    // Four-term Math.hypot compensation, kept scalar for the animation
    // path. A one-ulp shift can reverse shortest-arc alignment at pi.
    let x=small.x*small.x;
    let y=small.y*small.y;
    let xy=x+y;
    let z=small.z*small.z-((xy-x)-y);
    let xyz=xy+z;
    let w=small.w*small.w-((xyz-xy)-z);
    return top*sqrt(xyz+w);
}
pub fn normalize(q:Q)->Q { return divide(q,magnitude(q)); }
fn conjugate(q:Q)->Q { return quat(-q.x,-q.y,-q.z,q.w); }
fn align(q:Q,to:Q)->Q {
    return if dot(q,to)<0f64 { quat(-q.x,-q.y,-q.z,-q.w) } else { q };
}
fn product(a:Q,b:Q)->Q {
    return quat(
        a.w*b.x+a.x*b.w+a.y*b.z-a.z*b.y,
        a.w*b.y-a.x*b.z+a.y*b.w+a.z*b.x,
        a.w*b.z+a.x*b.y-a.y*b.x+a.z*b.w,
        a.w*b.w-a.x*b.x-a.y*b.y-a.z*b.z);
}
pub fn mul(a:Q,b:Q)->Q { return normalize(product(normalize(a),normalize(b))); }
pub fn inverse(q:Q)->Q { return conjugate(normalize(q)); }
pub fn fromAxisAngle(axis:r.Point,angle:f64)->Q {
    let half=angle/2f64;
    return extend(r.scale(m.divide(axis,m.len(axis)),m.sin(half)),m.cos(half));
}
pub fn angle(a:Q,b:Q)->f64 {
    let relative=product(inverse(a),normalize(b));
    return 2f64*m.atan2(m.len(point(relative)),m.abs(relative.w));
}
fn weighted(a:Q,b:Q,x:f64,y:f64,s:f64)->Q {
    return normalize(divide(quat(a.x*x+b.x*y,a.y*x+b.y*y,a.z*x+b.z*y,a.w*x+b.w*y),s));
}
pub fn nlerp(a:Q,b:Q,u:f64)->Q {
    let p=normalize(a);
    let t=r.sat(u);
    return weighted(p,align(normalize(b),p),1f64-t,t,1f64);
}
pub fn slerp(a:Q,b:Q,u:f64)->Q {
    let p=normalize(a);
    let q=align(normalize(b),p);
    let t=r.sat(u);
    let d=m.clamp(dot(p,q),-1f64,1f64);
    if d>0.9995f64 { return nlerp(p,q,t); }
    let theta=m.acos(d);
    return weighted(p,q,m.sin((1f64-t)*theta),m.sin(t*theta),m.sin(theta));
}
pub fn toMatrix(q:Q)->r.Matrix {
    let p=normalize(q);
    let x=p.x;
    let y=p.y;
    let z=p.z;
    let w=p.w;
    return r.axes(
        r.point(1f64-2f64*(y*y+z*z),2f64*(x*y-z*w),2f64*(x*z+y*w)),
        r.point(2f64*(x*y+z*w),1f64-2f64*(x*x+z*z),2f64*(y*z-x*w)),
        r.point(2f64*(x*z-y*w),2f64*(y*z+x*w),1f64-2f64*(x*x+y*y)));
}
pub fn rotate(q:Q,v:r.Point)->r.Point { return r.apply(toMatrix(q),v); }
pub fn proper(a:r.Matrix)->Bool {
    let b=r.multiply(r.transpose(a),a);
    let identity=r.identity();
    return m.abs(m.det(a)-1f64)<0.0001f64 &&
        m.largest(r.sub(b.x,identity.x))<0.0001f64 &&
        m.largest(r.sub(b.y,identity.y))<0.0001f64 &&
        m.largest(r.sub(b.z,identity.z))<0.0001f64;
}
pub fn fromMatrix(a:r.Matrix)->Q {
    let trace=m.trace(a);
    let skew=m.skew(a);
    if trace>0f64 {
        let s=2f64*sqrt(1f64+trace);
        return normalize(extend(m.divide(skew,s),s/4f64));
    }
    let i=m.dominant(a);
    let xy=a.x.y+a.y.x;
    let xz=a.x.z+a.z.x;
    let yz=a.y.z+a.z.y;
    if i==0 {
        let s=2f64*sqrt(1f64+a.x.x-a.y.y-a.z.z);
        return normalize(quat(s/4f64,xy/s,xz/s,skew.x/s));
    }
    if i==1 {
        let s=2f64*sqrt(1f64+a.y.y-a.z.z-a.x.x);
        return normalize(quat(xy/s,s/4f64,yz/s,skew.y/s));
    }
    let s=2f64*sqrt(1f64+a.z.z-a.x.x-a.y.y);
    return normalize(quat(xz/s,yz/s,s/4f64,skew.z/s));
}

fn log(q:Q)->r.Point {
    let v=point(q);
    let s=m.len(v);
    if s<=1e-12f64 { return v; }
    return m.divide(r.scale(v,m.atan2(s,q.w)),s);
}
fn exp(v:r.Point)->Q {
    let a=m.len(v);
    let s=if a>1e-12f64 { m.sin(a)/a } else { 1f64 };
    return extend(r.scale(v,s),m.cos(a));
}
fn control(keys:List<Q>,q:Q,i:u32,closed:Bool)->Q {
    let n=length(keys);
    if !closed && (i==0 || i+1==n) { return q; }
    let before=keys.at_or(if i==0 { n-1 } else { i-1 },q);
    let after=keys.at_or(if i+1==n { 0 } else { i+1 },q);
    let a=log(product(conjugate(q),align(before,q)));
    let b=log(product(conjugate(q),align(after,q)));
    return normalize(product(q,exp(r.scale(r.add(a,b),-0.25f64))));
}
record Spline { keys:List<Q>,controls:List<Q>,closed:Bool,squad:Bool, }
pub fn spline(rotations:List<Q>,closed:Bool,squad:Bool)->Spline {
    let keys=rotations.map(fn(q)=>normalize(q));
    let controls=keys.map_indexed(fn(i)=>fn(q)=>control(keys,q,i,closed));
    return Spline{keys:keys,controls:controls,closed:closed,squad:squad};
}
// Keep the raw typed operations available for validated animation data.
// Resolve length errors before checking keys, as KIT.Q.spline does.
pub fn checkedSpline(rotations:List<Q>,closed:Bool,squad:Bool)->Result<Spline,String> {
    let n=length(rotations);
    if n<2 || (closed && n<3) || n>4096 {
        return Err("Quaternion: spline needs 2–4096 rotations (three for a loop)");
    }
    var problem:String="";
    for key in rotations {
        if problem=="" {
            if !is_finite(key.x) || !is_finite(key.y) || !is_finite(key.z) || !is_finite(key.w) {
                problem="Quaternion: expected four finite components";
            } else {
                let norm=magnitude(key);
                if norm<=1e-12f64 || !is_finite(norm) {
                    problem="Quaternion: rotation must have nonzero finite norm";
                }
            }
        }
    }
    if problem!="" { return Err(problem); }
    return Ok(spline(rotations,closed,squad));
}
// Preserve both rounding steps in ((u % 1) + 1) % 1. The signed
// remainder selects the side of a knot, hence the quaternion sign.
fn loopPosition(u:f64)->f64 {
    let part=m.frac(m.abs(u));
    return m.frac(if u<0f64 { 1f64-part } else { 1f64+part });
}
pub fn sample(path:Spline,u:f64)->Q {
    let n=length(path.keys);
    let spans=if path.closed { n } else { n-1 };
    let position=(if path.closed { loopPosition(u) } else { r.sat(u) })*f64_from_u32(spans);
    let i=m.unsigned(r.min(f64_from_u32(spans-1),floor(position)));
    let j=if i+1==n { 0 } else { i+1 };
    let t=position-f64_from_u32(i);
    let orientation=slerp(path.keys.at_or(i,id()),path.keys.at_or(j,id()),t);
    if !path.squad { return orientation; }
    let curve=slerp(path.controls.at_or(i,id()),path.controls.at_or(j,id()),t);
    return slerp(orientation,curve,2f64*t*(1f64-t));
}
pub fn checkedSample(path:Spline,u:f64)->Result<Q,String> {
    if !is_finite(u) { return Err("Quaternion: spline coordinate must be finite"); }
    return Ok(sample(path,u));
}

// KIT.Q.spline exposes the normalized input keys in their original
// hemispheres. Aligned neighbours and interpolation controls are private
// to evaluation and must not leak into the serialized path.
record SplineOptions {closed:Bool,method:String,}
record Snapshot {rotations:List<Q>,options:SplineOptions,}
pub fn splineDefaults()->SplineOptions {return SplineOptions{closed:false,method:"squad"};}
pub fn configuredSpline(rotations:List<Q>,options:SplineOptions)->Result<Spline,String> {
    if options.method!="squad" && options.method!="slerp" {
        return Err("Quaternion: invalid spline settings");
    }
    return checkedSpline(rotations,options.closed,options.method=="squad");
}
pub fn count(path:Spline)->u32 {return length(path.keys);}
pub fn options(path:Spline)->SplineOptions {
    return SplineOptions{closed:path.closed,method:if path.squad {"squad"} else {"slerp"}};
}
pub fn snapshot(path:Spline)->Snapshot {
    return Snapshot{rotations:path.keys,options:options(path)};
}
pub fn matrix(path:Spline,u:f64)->Result<r.Matrix,String> {
    return checkedSample(path,u).fold(fn(v)=>Ok(toMatrix(v)),fn(e)=>Err(e));
}
