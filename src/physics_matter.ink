module StudioPhysicsMatter;
import "rig.ink" as r;
import "geometry_math.ink" as g;

record Node { q:r.Point,x:r.Point,m:f64, }
record Rest { center:r.Point, mass:f64, inv:r.Matrix, solid:Bool, }
record Cluster { pose:r.Matrix, rotation:r.Matrix, goals:List<r.Point>, }
record Body { x:r.Point,v:r.Point, }
record Splat { position:r.Point,cov:r.Matrix, }
fn accumulate(total:r.Matrix,left:r.Point,right:r.Point)->r.Matrix {
    return r.axes(g.mad(total.x,right,left.x),g.mad(total.y,right,left.y),g.mad(total.z,right,left.z));
}
fn blank()->r.Matrix { return r.axes(r.zero(),r.zero(),r.zero()); }
fn identity_plus(a:r.Matrix,k:f64)->r.Matrix {
    return r.axes(r.point(a.x.x+k,a.x.y,a.x.z),r.point(a.y.x,a.y.y+k,a.y.z),r.point(a.z.x,a.z.y,a.z.z+k));
}
// Each material cell sees its 26 neighbours. Save the regularized inverse
// once, even on a seam or a locally planar part of the surface.
pub fn rest(nodes:List<Node>)->Rest {
    let mass=foldl(nodes,0f64,fn(p)=>fn(old)=>old+p.m);
    let total=foldl(nodes,r.zero(),fn(p)=>fn(old)=>g.mad(old,p.q,p.m));
    let center=r.scale(total,1f64/mass);
    let covariance=foldl(nodes,blank(),fn(p)=>fn(old)=>
        accumulate(old,r.scale(r.sub(p.q,center),p.m),r.sub(p.q,center)));
    let tr=covariance.x.x+covariance.y.y+covariance.z.z;
    let solid=length(nodes)>4 && g.det(covariance)>0.0002f64*tr*tr*tr;
    let inv=g.inv(identity_plus(covariance,0.0001f64+0.001f64*tr));
    return Rest{center:center,mass:mass,inv:inv,solid:solid};
}
fn blend(a:f64,b:f64,scale:f64,beta:f64)->f64 {
    return a*(1f64-beta)+g.clamp(b/scale,a-0.7f64,a+0.7f64)*beta;
}
fn shape(a:r.Point,b:r.Point,scale:f64,beta:f64)->r.Point {
    return r.point(blend(a.x,b.x,scale,beta),blend(a.y,b.y,scale,beta),blend(a.z,b.z,scale,beta));
}
fn deform(rotation:r.Matrix,covariance:r.Matrix,rest:Rest,beta:f64)->r.Matrix {
    if !rest.solid || beta<=0f64 {return rotation;}
    let affine=r.multiply(covariance,rest.inv);
    let volume=g.det(affine);
    if volume<=0.3f64 || volume>=3.5f64 {return rotation;}
    // The volume gate keeps the positive cube root in [0.66, 1.52].
    let scale=repeat(7,1f64,fn(i)=>fn(s)=>(2f64*s+volume/(s*s))/3f64);
    return r.axes(shape(rotation.x,affine.x,scale,beta),shape(rotation.y,affine.y,scale,beta),
        shape(rotation.z,affine.z,scale,beta));
}
pub fn match_cluster(nodes:List<Node>,rest:Rest,last:r.Matrix,beta:f64)->Cluster {
    let total=foldl(nodes,r.zero(),fn(p)=>fn(old)=>g.mad(old,p.x,p.m));
    let center=g.divide(total,rest.mass);
    let covariance=foldl(nodes,blank(),fn(p)=>fn(old)=>
        accumulate(old,r.scale(r.sub(p.x,center),p.m),r.sub(p.q,rest.center)));
    let rot=if length(nodes)>1 {g.turnOf(covariance,last,4)} else {last};
    let pose=deform(rot,covariance,rest,beta);
    let goals=nodes.map(fn(p)=>r.add(r.apply(pose,r.sub(p.q,rest.center)),center));
    return Cluster{pose:pose,rotation:rot,goals:goals};
}
pub fn poke(x:r.Point,v:r.Point,at:r.Point,dir:r.Point,strength:f64,radius:f64)->r.Point {
    let d=g.dist(x,at);
    if d>=radius {return v;}
    return g.mad(v,dir,strength*(1f64-d/radius));
}
pub fn integrate(body:Body,goal:r.Point,weight:f64,stiff:f64,gravity:f64,damping:f64,limit_speed:f64)->Body {
    let h=1f64/120f64;
    let towards=r.sub(g.divide(goal,weight),body.x);
    let dv=g.divide(r.scale(towards,stiff),h);
    let v=r.scale(r.add(body.v,r.point(dv.x,dv.y-gravity*h,dv.z)),r.max(0f64,1f64-damping*h));
    let speed=g.len(v);
    let motion=if speed>limit_speed {r.scale(v,limit_speed/speed)} else {v};
    return Body{x:g.mad(body.x,motion,h),v:motion};
}
pub fn land(body:Body,y:f64)->Body {
    if body.x.y>=y {return body;}
    let v=body.v;
    return Body{x:r.point(body.x.x,y,body.x.z),
        v:r.point(v.x*0.8f64,if v.y<0f64 {v.y*(-0.3f64)} else {v.y},v.z*0.8f64)};
}
pub fn transform(pose:r.Matrix,center:r.Point,target:r.Point,splat:Splat)->Splat {
    let position=r.add(r.apply(pose,r.sub(splat.position,center)),target);
    let cov=r.multiply(r.multiply(pose,splat.cov),r.transpose(pose));
    return Splat{position:position,cov:cov};
}
pub fn fall(body:Body,dt:f64)->Body {
    let h=r.min(dt,0.033f64);
    let velocity=r.point(body.v.x,body.v.y-16f64*h,body.v.z);
    return Body{v:velocity,x:g.mad(body.x,velocity,h)};
}
pub fn sand_direction(height:f64,neighbours:List<f64>,cell:f64,slope:f64)->u32 {
    var best:f64=slope*cell*0.8f64;
    var direction:u32=4;
    for i in 0..4 {
        let diff=height-neighbours.at_or(i,height);
        if diff>best { best=diff;direction=i; }
    }
    return direction;
}
