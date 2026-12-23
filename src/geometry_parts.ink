module StudioGeometryParts;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_planes.ink" as order;
import "geometry_profile.ink" as p;
import "js_math.ink" as math;

record Shape {center:r.Point,frame:r.Matrix,torus:Bool,radii:r.Point,major:f64,minor:f64,res:f64,}
record Face {ids:List<u32>,uv:List<p.UV>,}
record Part {points:List<r.Point>,faces:List<Face>,}
fn world(s:Shape,x:f64,y:f64,z:f64)->r.Point {
    let v=m.mad(s.center,s.frame.x,x);
    return m.mad(m.mad(v,s.frame.y,y),s.frame.z,z);
}
fn face(reverse:Bool,ids:List<u32>,uv:List<p.UV>)->Face {
    if !reverse {return Face{ids:ids,uv:uv};}
    let n=length(ids);
    let back=order.indices(n).map(fn(i)=>n-1-i);
    return Face{ids:back.map(fn(i)=>ids.at_or(i,0)),uv:back.map(fn(i)=>uv.at_or(i,p.uv(0f64,0f64)))};
}
fn ratio(i:u32,n:u32)->f64 {return f64_from_u32(i)/f64_from_u32(n);}
fn azimuth(i:u32,n:u32)->f64 {return f64_from_u32(i)*r.tau()/f64_from_u32(n);}
fn segments(size:f64,base:f64,lo:f64,hi:f64)->u32 {
    return m.unsigned(m.clamp(ceil(r.tau()*size/base),lo,hi));
}
fn tubeVertex(s:Shape,a:f64,b:f64)->r.Point {
    let radius=s.major+s.minor*math.cos(b);
    return world(s,radius*math.cos(a),s.minor*math.sin(b),radius*math.sin(a));
}
fn toroid(s:Shape,ring:u32,rev:Bool)->Part {
    let tube=segments(s.minor,1.6f64*s.res,8f64,16f64);
    let columns=order.indices(tube);
    var points:Buffer<r.Point>=Buffer.empty();
    var faces:Buffer<Face>=Buffer.empty();
    for i in order.indices(ring) {
        let a=ratio(i,ring);
        let b=ratio(i+1,ring);
        let k=rem_or(i+1,ring,0);
        for j in columns {
            points=points.push(tubeVertex(s,azimuth(i,ring),azimuth(j,tube)));
            let c=ratio(j,tube);
            let d=ratio(j+1,tube);
            let l=rem_or(j+1,tube,0);
            let ids=[i*tube+j,i*tube+l,k*tube+l,k*tube+j];
            faces=faces.push(face(rev,ids,[p.uv(a,c),p.uv(a,d),p.uv(b,d),p.uv(b,c)]));
        }
    }
    return Part{points:points.freeze(),faces:faces.freeze()};
}
fn bodyVertex(s:Shape,a:f64,b:f64)->r.Point {
    let lat=math.sin(b);
    return world(s,s.radii.x*lat*math.cos(a),s.radii.y*math.cos(b),s.radii.z*lat*math.sin(a));
}
fn bodyPoints(s:Shape,ring:u32,rows:u32)->List<r.Point> {
    var points:Buffer<r.Point>=Buffer.empty();
    points=points.push(world(s,0f64,s.radii.y,0f64));
    let columns=order.indices(ring);
    for j in order.indices(rows).drop(1) {
        let b=f64_from_u32(j)*r.pi()/f64_from_u32(rows);
        for i in columns {points=points.push(bodyVertex(s,azimuth(i,ring),b));}
    }
    points=points.push(world(s,0f64,-s.radii.y,0f64));
    return points.freeze();
}
fn bodyFace(i:u32,j:u32,ring:u32,rows:u32,rev:Bool)->Face {
    let a=ratio(i,ring);
    let b=ratio(i+1,ring);
    let mid=(a+b)/2f64;
    let c=ratio(j,rows);
    let d=ratio(j+1,rows);
    let x=1+ring*j+i;
    let y=1+ring*j+rem_or(i+1,ring,0);
    if j==0 {return face(rev,[0,y,x],[p.uv(mid,0f64),p.uv(b,d),p.uv(a,d)]);}
    if j+1==rows {return face(rev,[x-ring,y-ring,1+ring*j],[p.uv(a,c),p.uv(b,c),p.uv(mid,1f64)]);}
    return face(rev,[x-ring,y-ring,y,x],[p.uv(a,c),p.uv(b,c),p.uv(b,d),p.uv(a,d)]);
}
fn ellipsoid(s:Shape,ring:u32,rev:Bool)->Part {
    let rows=m.unsigned(m.clamp(ceil(f64_from_u32(ring)/2f64),6f64,28f64));
    let points=bodyPoints(s,ring,rows);
    var faces:Buffer<Face>=Buffer.empty();
    let latitudes=order.indices(rows);
    for i in order.indices(ring) {
        for j in latitudes {faces=faces.push(bodyFace(i,j,ring,rows,rev));}
    }
    return Part{points:points,faces:faces.freeze()};
}
pub fn analytic(s:Shape)->Part {
    let rev=r.dot(r.cross(s.frame.x,s.frame.y),s.frame.z)<0f64;
    let size=if s.torus {s.major+s.minor} else {math.max(s.radii.x,math.max(s.radii.y,s.radii.z))};
    let ring=segments(size,2f64*s.res,12f64,64f64);
    if s.torus {return toroid(s,ring,rev);}
    return ellipsoid(s,ring,rev);
}
