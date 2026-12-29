module Studio.PropsSamples;
import "props_geometry.ink" as geo;
import "props_natural.ink" as natural;
import "props_ground.ink" as ground;
import "geometry_profile.ink" as profile;
import "geometry_sdf.ink" as sdf;
import "sampling.ink" as sampling;
import "rig.ink" as r;
import "js_math.ink" as m;

// kpx-pixel samples a square in each face's own tangent frame, rejecting
// points outside the other halfspaces. Repeated addition and the inclusive
// upper limit affect the last row when spacing divides the diameter.
record Axis {coordinate:f64,values:Buffer<f64>,}
fn grid(bound:f64,step:f64)->List<f64> {
    let count=sampling.sample_count(ceil(2f64*bound/step)+1f64);
    let initial=Axis{coordinate: -bound,values:Buffer.empty()};
    let out=repeat_until(count,initial,fn(a)=>a.coordinate>bound,fn(i)=>fn(a)=>
        Axis{coordinate:a.coordinate+step,values:a.values.push(a.coordinate)});
    return out.values.freeze();
}
fn tangent(n:r.Point)->r.Point {
    let axis=if m.abs(n.y)>0.9f64 {r.identity().x} else {r.identity().y};
    let v=r.cross(n,axis);
    return ground.normalize(v.x,v.y,v.z);
}
fn inside(others:List<profile.Plane>,q:r.Point,margin:f64)->Bool {
    return foldl(others,true,fn(face)=>fn(ok)=>ok && r.dot(q,face.n)-face.d<=margin);
}
fn facets(a:natural.Rock,c:r.Point,bound:f64,spacing:f64)->List<r.Point> {
    let step=spacing*0.75f64;
    let coords=grid(bound,step);
    var out:Buffer<r.Point>=Buffer.empty();
    var i:u32=0;
    for face in a.planes {
        let u=tangent(face.n);
        let v=r.cross(face.n,u);
        let origin=r.scale(face.n,face.d);
        let others=a.planes.take(i).concat(a.planes.drop(i+1));
        for x in coords {
            let line=r.add(origin,r.scale(u,x));
            for y in coords {
                let q=r.add(line,r.scale(v,y));
                if inside(others,q,step*0.5f64) {out=out.push(r.add(c,q));}
            }
        }
        i=i+1;
    }
    return out.freeze();
}
fn lathe(a:geo.Lathe,c:r.Point,spacing:f64)->List<r.Point> {
    let rows=sdf.profileTimes(a.height,spacing);
    let side=rows.map(fn(t)=>geo.radius(a.curve,t));
    return sampling.profile_candidates(c,None,a.height,side,geo.radius(a.curve,0f64),geo.radius(a.curve,1f64),spacing);
}
// Candidate points precede projection onto the final field. In particular,
// a leaf starts on its ellipsoid and then follows the cluster relief.
pub fn candidates(s:geo.Solid,spacing:f64)->List<r.Point> {
    if !(spacing>0f64 && is_finite(spacing)) {return [];}
    return match s.geometry {
        geo.Geometry.Native(shape)=>sampling.model_candidates(shape,spacing),
        geo.Geometry.Rock(shape)=>facets(shape,s.center,s.bound,spacing),
        geo.Geometry.Leaf(shape)=>sampling.ellipsoid_points(shape.radii,spacing).map(fn(v)=>r.add(v,s.center)),
        geo.Geometry.Lathe(shape)=>lathe(shape,s.center,spacing),
    };
}
pub fn samples(s:geo.Solid)->List<r.Point> {return candidates(s,s.res);}
