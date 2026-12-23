module StudioGeometrySurface;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_spatial.ink" as s;
import "geometry_profile.ink" as profile;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Frame { p:r.Point,n:r.Point,tangent:r.Point,bitangent:r.Point,uv:profile.UV, }
record Plane { origin:r.Point,u:r.Point,v:r.Point,uu:f64,vv:f64,uv:f64,det:f64,n:r.Point, }
fn eps()->f64 { return 1e-8f64; }
fn unit(x:f64)->Bool { return x>=0f64 && x<=1f64; }
pub fn inside(uv:profile.UV)->Bool { return unit(uv.x) && unit(uv.y); }
pub fn plane(origin:r.Point,u:r.Point,v:r.Point)->Plane {
    let uu=r.dot(u,u);
    let vv=r.dot(v,v);
    let uv=r.dot(u,v);
    let det=uu*vv-uv*uv;
    return Plane{origin:origin,u:u,v:v,uu:uu,vv:vv,uv:uv,det:det,n:m.unit(r.cross(u,v))};
}
pub fn planePoint(plane:Plane,at:profile.UV)->r.Point {
    return r.add(plane.origin,r.add(r.scale(plane.u,at.x),r.scale(plane.v,at.y)));
}
pub fn planeFrame(plane:Plane,at:profile.UV)->Frame {
    return Frame{p:planePoint(plane,at),n:plane.n,tangent:m.unit(plane.u),bitangent:m.unit(plane.v),uv:at};
}
fn corners()->List<profile.UV> {
    return [profile.uv(0f64,0f64),profile.uv(1f64,0f64),profile.uv(1f64,1f64),profile.uv(0f64,1f64)];
}
pub fn planeBounds(plane:Plane)->s.Box { return s.boxOf(corners().map(fn(at)=>planePoint(plane,at))); }
pub fn planeProject(plane:Plane,p:r.Point)->profile.UV {
    let q=r.sub(p,plane.origin);
    let a=r.dot(q,plane.u);
    let b=r.dot(q,plane.v);
    return profile.uv((a*plane.vv-b*plane.uv)/plane.det,(b*plane.uu-a*plane.uv)/plane.det);
}
fn fraction(a:r.Point,b:r.Point,p:r.Point)->f64 {
    let d=r.sub(b,a);
    return r.sat(r.dot(r.sub(p,a),d)/r.dot(d,d));
}
pub fn segment(a:profile.UV,b:profile.UV,x:r.Point,y:r.Point,p:r.Point)->profile.UV {
    let u=fraction(x,y,p);
    return profile.uv(r.mix(a.x,b.x,u),r.mix(a.y,b.y,u));
}
record Candidate { uv:profile.UV,distance:f64, }
fn candidate(uv:profile.UV,distance:f64)->Candidate { return Candidate{uv:uv,distance:distance}; }
fn initial()->Candidate { return candidate(profile.uv(0f64,0f64),math.infinity()); }
fn best(a:Candidate,b:Candidate)->Candidate { return if b.distance<a.distance { b } else { a }; }
pub fn planeClosest(plane:Plane,p:r.Point)->profile.UV {
    let at=planeProject(plane,p);
    if inside(at) { return at; }
    var nearest:Candidate=initial();
    for edge in profile.ring(corners()) {
        let q=segment(edge.a,edge.b,planePoint(plane,edge.a),planePoint(plane,edge.b),p);
        nearest=best(nearest,candidate(q,m.dist(p,planePoint(plane,q))));
    }
    return nearest.uv;
}
record Hit { found:Bool,uv:profile.UV,distance:f64, }
fn miss()->Hit { return Hit{found:false,uv:profile.uv(0f64,0f64),distance:0f64}; }
fn inRange(x:f64)->Bool { return x>=-eps() && x<=1f64+eps(); }
pub fn planeRay(plane:Plane,a:r.Point,v:r.Point,limit:f64)->Hit {
    let den=r.dot(plane.n,v);
    if m.abs(den)<eps() { return miss(); }
    let t=r.dot(plane.n,r.sub(plane.origin,a))/den;
    if t<0f64 || t>limit { return miss(); }
    let uv=planeProject(plane,m.mad(a,v,t));
    return Hit{found:inRange(uv.x)&&inRange(uv.y),uv:uv,distance:t};
}

record Cylinder {
    origin:r.Point,x:r.Point,y:r.Point,z:r.Point,radii:profile.UV,height:f64,start:f64,sweep:f64,
    closed:Bool,valid:Bool,
}
pub fn cylinder(origin:r.Point,axis:r.Point,ref:r.Point,radii:profile.UV,height:f64,start:f64,sweep:f64)->Cylinder {
    let y=m.unit(axis);
    let flat=r.sub(ref,r.scale(y,r.dot(ref,y)));
    let x=m.unit(flat);
    let z=m.unit(r.cross(x,y));
    return Cylinder{origin:origin,x:x,y:y,z:z,radii:radii,height:height,start:start,sweep:sweep,
        closed:m.abs(sweep-r.tau())<eps(),valid:m.len(flat)>=eps()};
}
fn extent(x:r.Point,z:r.Point)->r.Point {
    return r.point(math.hypot(x.x,z.x),math.hypot(x.y,z.y),math.hypot(x.z,z.z));
}
pub fn cylinderBounds(c:Cylinder)->s.Box {
    let delta=extent(r.scale(c.x,c.radii.x),r.scale(c.z,c.radii.y));
    let step=r.scale(c.y,c.height);
    return s.box(r.add(r.sub(c.origin,delta),s.lo(r.zero(),step)),r.add(r.add(c.origin,delta),s.hi(r.zero(),step)));
}
fn radial(c:Cylinder,x:f64,z:f64)->r.Point { return r.add(r.scale(c.x,x),r.scale(c.z,z)); }
fn surfacePoint(c:Cylinder,y:f64,x:f64,z:f64)->r.Point {
    return r.add(c.origin,r.add(r.scale(c.y,c.height*y),radial(c,c.radii.x*x,c.radii.y*z)));
}
pub fn cylinderFrame(c:Cylinder,uv:profile.UV)->Frame {
    let angle=c.start+uv.x*c.sweep;
    let x=math.cos(angle);
    let z=math.sin(angle);
    let p=surfacePoint(c,uv.y,x,z);
    let n=m.unit(radial(c,x/c.radii.x,z/c.radii.y));
    let tangent=m.unit(radial(c,-c.radii.x*z,c.radii.y*x));
    return Frame{p:p,n:n,tangent:tangent,bitangent:c.y,uv:uv};
}
fn periodic(x:f64,n:f64)->f64 { return number.remainder(number.remainder(x,n)+n,n); }
pub fn cylinderProject(c:Cylinder,p:r.Point)->profile.UV {
    let q=r.sub(p,c.origin);
    let a=math.atan2(r.dot(q,c.z)/c.radii.y,r.dot(q,c.x)/c.radii.x);
    let offset=periodic(a-c.start,r.tau());
    return profile.uv(offset/c.sweep,r.dot(q,c.y)/c.height);
}
record Search { c:Cylinder,p:r.Point,transform:r.Transform,world:Bool,y:f64, }
fn score(q:Search,u:f64)->Candidate {
    let a=q.c.start+u*q.c.sweep;
    let x=math.cos(a);
    let z=math.sin(a);
    if !q.world { return candidate(profile.uv(u,q.y),m.dist(q.p,surfacePoint(q.c,q.y,x,z))); }
    let p0=r.place(q.transform,surfacePoint(q.c,0f64,x,z));
    let p1=r.place(q.transform,surfacePoint(q.c,1f64,x,z));
    let y=fraction(p0,p1,q.p);
    let sample=r.place(q.transform,surfacePoint(q.c,y,x,z));
    return candidate(profile.uv(u,y),m.dist(sample,q.p));
}
fn search(q:Search)->Candidate {
    var nearest:Candidate=initial();
    for i in 0..33 { nearest=best(nearest,score(q,f64_from_u32(i)/32f64)); }
    let x=nearest.uv.x;
    let w=1f64/32f64;
    var lo:f64=if q.c.closed { x-w } else { r.max(0f64,x-w) };
    var hi:f64=if q.c.closed { x+w } else { r.min(1f64,x+w) };
    for i in 0..32 {
        if !q.world || i<30 {
            let a=lo+(hi-lo)/3f64;
            let b=hi-(hi-lo)/3f64;
            if score(q,a).distance<score(q,b).distance { hi=b; } else { lo=a; }
        }
    }
    if q.world { return best(nearest,score(q,(lo+hi)/2f64)); }
    for u in [lo,(lo+hi)/2f64,hi,0f64,1f64] { nearest=best(nearest,score(q,u)); }
    return nearest;
}
pub fn cylinderClosest(c:Cylinder,p:r.Point,t:r.Transform,world:Bool)->profile.UV {
    let at=cylinderProject(c,p);
    let y=r.sat(at.y);
    if !world && c.closed && m.abs(c.radii.x-c.radii.y)<eps() { return profile.uv(at.x,y); }
    let q=Search{c:c,p:p,transform:t,world:world,y:y};
    let nearest=search(q).uv;
    if !world && c.closed { return profile.uv(periodic(nearest.x,1f64),nearest.y); }
    return nearest;
}
fn roots(c:Cylinder,origin:r.Point,v:r.Point)->List<f64> {
    let p=r.sub(origin,c.origin);
    let x=r.dot(p,c.x)/c.radii.x;
    let z=r.dot(p,c.z)/c.radii.y;
    let dx=r.dot(v,c.x)/c.radii.x;
    let dz=r.dot(v,c.z)/c.radii.y;
    let a=dx*dx+dz*dz;
    let b=2f64*(x*dx+z*dz);
    let dd=x*x+z*z-1f64;
    let disc=b*b-4f64*a*dd;
    if a<eps()*eps() || disc<0f64 { return []; }
    return [(-b-sqrt(disc))/(2f64*a),(-b+sqrt(disc))/(2f64*a)];
}
pub fn cylinderRay(c:Cylinder,a:r.Point,v:r.Point,limit:f64)->Hit {
    var hit:Hit=miss();
    for t in roots(c,a,v) {
        if !hit.found && t>=0f64 && t<=limit {
            let uv=cylinderProject(c,m.mad(a,v,t));
            hit=Hit{found:inRange(uv.y) && (c.closed || uv.x<=1f64+eps()),uv:uv,distance:t};
        }
    }
    return hit;
}
pub fn projectFrame(t:r.Transform,frame:Frame)->Frame {
    return Frame{p:r.place(t,frame.p),n:s.normal(t,frame.n),tangent:m.unit(r.apply(t.axes,frame.tangent)),
        bitangent:m.unit(r.apply(t.axes,frame.bitangent)),uv:frame.uv};
}

// Lifted chart coordinates stay continuous through the orientation-reversing
// seam on a Möbius strip and Klein bottle. Canonical coordinates carry the
// sign used to orient the differential across the strip.
record Joins { periodicU:Bool,periodicV:Bool,twistedU:Bool, }
pub fn topology(u:String,v:String)->Joins {
    return Joins{periodicU:u!="open",periodicV:v=="periodic",twistedU:u=="flip-v"};
}
pub fn contains(j:Joins,at:profile.UV)->Bool {
    return m.abs(at.x)<=1e7f64 && m.abs(at.y)<=1e7f64 && (j.periodicU || unit(at.x)) && (j.periodicV || unit(at.y));
}
pub fn orientation(j:Joins,lap:f64)->f64 {
    if j.twistedU && m.abs(number.remainder(lap,2f64))==1f64 { return -1f64; }
    return 1f64;
}
fn across(j:Joins,b:f64,sign:f64)->f64 {
    if sign==1f64 { return b; }
    return if j.periodicV { -b } else { 1f64-b };
}
record Canonical { uv:profile.UV,orientation:f64, }
pub fn canonical(j:Joins,at:profile.UV)->Canonical {
    let sign=orientation(j,floor(at.x));
    let v=across(j,at.y,sign);
    return Canonical{uv:profile.uv(if j.periodicU { m.frac(at.x) } else { at.x },
        if j.periodicV { m.frac(v) } else { v }),orientation:sign};
}
pub fn liftNear(j:Joins,at:profile.UV,reference:profile.UV,size:profile.UV)->profile.UV {
    let uv=canonical(j,at).uv;
    let lap=number.round(reference.x-uv.x);
    let images=if j.periodicU { [lap,lap-1f64,lap+1f64] } else { [0f64] };
    var nearest:Candidate=initial();
    for k in images {
        let v=across(j,uv.y,orientation(j,k));
        let y=if j.periodicV { v+number.round(reference.y-v) } else { v };
        let x=uv.x+k;
        let d=math.hypot((x-reference.x)*size.x,(y-reference.y)*size.y);
        nearest=best(nearest,candidate(profile.uv(x,y),d));
    }
    return nearest.uv;
}
record Chart { kind:String,origin:r.Point,radius:f64,span:f64,turns:f64, }
record Differential { p:r.Point,du:r.Point,dv:r.Point, }
record Lifted { frame:Frame,du:r.Point,dv:r.Point,orientation:f64, }
fn rotateSurface(x:f64,y:f64,c:f64,sine:f64)->r.Point { return r.point(x*c,y,x*sine); }
fn mobius(d:Chart,at:profile.UV)->Differential {
    let a=r.tau()*at.x;
    let t=a*d.turns/2f64;
    let c=math.cos(a);
    let sine=math.sin(a);
    let w=(2f64*at.y-1f64)*d.span;
    let x=math.cos(t);
    let y=math.sin(t);
    let radius=d.radius+w*x;
    let delta=-r.pi()*d.turns*w*y;
    let du=r.point(delta*c-r.tau()*radius*sine,r.pi()*d.turns*w*x,delta*sine+r.tau()*radius*c);
    return Differential{p:rotateSurface(radius,w*y,c,sine),du:du,dv:rotateSurface(2f64*d.span*x,2f64*d.span*y,c,sine)};
}
fn kleinAcross(a:f64,b:f64,tube:f64)->profile.UV {
    let dx=r.tau()*tube*math.cos(b);
    let dy=2f64*r.tau()*tube*math.cos(2f64*b);
    let c=math.cos(a/2f64);
    let sine=math.sin(a/2f64);
    return profile.uv(c*dx-sine*dy,sine*dx+c*dy);
}
fn klein(d:Chart,at:profile.UV)->Differential {
    let a=r.tau()*at.x;
    let b=r.tau()*at.y;
    let c=math.cos(a);
    let sine=math.sin(a);
    let ct=math.cos(a/2f64);
    let st=math.sin(a/2f64);
    let x=d.span*math.sin(b);
    let y=d.span*math.sin(2f64*b);
    let radial=ct*x-st*y;
    let lift=st*x+ct*y;
    let radius=d.radius+radial;
    let delta=kleinAcross(a,b,d.span);
    let du=r.point(-r.pi()*lift*c-r.tau()*radius*sine,r.pi()*radial,-r.pi()*lift*sine+r.tau()*radius*c);
    return Differential{p:rotateSurface(radius,lift,c,sine),du:du,dv:rotateSurface(delta.x,delta.y,c,sine)};
}
fn helicoid(d:Chart,at:profile.UV)->Differential {
    let span=r.tau()*d.turns;
    let h=d.span*d.turns;
    let a=(at.x-0.5f64)*span;
    let radius=(2f64*at.y-1f64)*d.radius;
    let c=math.cos(a);
    let sine=math.sin(a);
    let p=rotateSurface(radius,(at.x-0.5f64)*h,c,sine);
    return Differential{p:p,du:r.point(-span*radius*sine,h,span*radius*c),dv:rotateSurface(2f64*d.radius,0f64,c,sine)};
}
fn catenoid(d:Chart,at:profile.UV)->Differential {
    let a=r.tau()*at.x;
    let h=(at.y-0.5f64)*d.span;
    let radius=d.radius*math.cosh(h/d.radius);
    let dr=d.span*math.sinh(h/d.radius);
    let c=math.cos(a);
    let sine=math.sin(a);
    return Differential{p:rotateSurface(radius,h,c,sine),du:r.point(-r.tau()*radius*sine,0f64,r.tau()*radius*c),
        dv:rotateSurface(dr,d.span,c,sine)};
}
fn differential(d:Chart,at:profile.UV)->Differential {
    if d.kind=="mobius" { return mobius(d,at); }
    if d.kind=="klein" { return klein(d,at); }
    if d.kind=="helicoid" { return helicoid(d,at); }
    return catenoid(d,at);
}
fn span(x:f64,y:f64)->r.Point { return r.point(x,y,x); }
pub fn chartExtent(d:Chart)->r.Point {
    if d.kind=="mobius" { return span(d.radius+d.span,d.span); }
    if d.kind=="klein" { return span(d.radius+sqrt(2f64)*d.span,sqrt(2f64)*d.span); }
    if d.kind=="helicoid" { return span(d.radius,m.abs(d.span*d.turns)/2f64); }
    return span(d.radius*math.cosh(d.span/(2f64*d.radius)),d.span/2f64);
}
pub fn chartBounds(origin:r.Point,extent:r.Point)->s.Box { return s.box(r.sub(origin,extent),r.add(origin,extent)); }
fn axis(p:r.Point,world:Bool)->r.Point {
    if world { return r.scale(p,1f64/m.len(p)); }
    return m.unit(p);
}
fn lift(d:Differential,uv:profile.UV,sign:f64,world:Bool)->Lifted {
    let tangent=axis(d.du,world);
    let n=axis(r.cross(tangent,axis(d.dv,world)),world);
    let frame=Frame{p:d.p,n:n,tangent:tangent,bitangent:r.cross(n,tangent),uv:uv};
    return Lifted{frame:frame,du:d.du,dv:d.dv,orientation:sign};
}
pub fn chartFrame(d:Chart,j:Joins,at:profile.UV)->Lifted {
    let q=canonical(j,at);
    let delta=differential(d,q.uv);
    let f=Differential{p:r.add(d.origin,delta.p),du:delta.du,dv:r.scale(delta.dv,q.orientation)};
    return lift(f,q.uv,q.orientation,false);
}
pub fn chartTransform(t:r.Transform,d:Differential,at:profile.UV,sign:f64)->Lifted {
    let f=Differential{p:r.place(t,d.p),du:r.apply(t.axes,d.du),dv:r.apply(t.axes,d.dv)};
    return lift(f,at,sign,true);
}
