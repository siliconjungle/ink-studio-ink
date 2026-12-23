module StudioGeometryPrisms;
import "rig.ink" as r;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as g;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

fn eps()->f64 {return 1e-8f64;}
record Face { normal:r.Point,offset:f64,kind:String,edge:u32, }
record Prism { planes:List<Face>,error:String, }
record Reference { area:f64,a:u32,b:u32, }
fn badPrism(reason:String)->Prism {return Prism{planes:[],error:reason};}
fn reference(upper:List<r.Point>)->Reference {
    let origin=g.vec(upper.at_or(0,r.zero()));
    var best:Reference=Reference{area:0f64,a:0,b:0};
    var i:u32=1;
    for end in upper.drop(2) {
        let q=g.vec(upper.at_or(i,r.zero()));
        let area=p.turn(origin,q,g.vec(end));
        if math.abs(area)>math.abs(best.area) {best=Reference{area:area,a:i,b:i+1};}
        i=i+1;
    }
    return best;
}
fn cap(ring:List<r.Point>,ref:Reference,sign:f64,kind:String)->Face {
    let origin=ring.at_or(0,r.zero());
    let a=r.sub(ring.at_or(ref.a,r.zero()),origin);
    let b=r.sub(ring.at_or(ref.b,r.zero()),origin);
    let n=m.unit(r.cross(a,b));
    let normal=r.scale(n,sign*math.sign(n.y));
    return Face{normal:normal,offset:r.dot(normal,origin),kind:kind,edge:0};
}
fn planar(row:List<r.Point>,face:Face)->Bool {
    return is_finite(face.offset)&&foldl(row,true,
        fn(q)=>fn(ok)=>ok&&math.abs(r.dot(face.normal,q)-face.offset)<=eps());
}
fn aligned(lower:List<r.Point>,upper:List<r.Point>)->Bool {
    var ok:Bool=true;
    var high:Bool=false;
    var i:u32=0;
    for a in lower {
        let b=upper.at_or(i,r.zero());
        if math.abs(a.x-b.x)>eps() || math.abs(a.z-b.z)>eps() || a.y>b.y+eps() {ok=false;}
        if b.y-a.y>eps() {high=true;}
        i=i+1;
    }
    return ok&&high;
}
fn sides(upper:List<r.Point>,sign:f64)->Prism {
    var error:String="";
    var planes:Buffer<Face>=Buffer.empty();
    var i:u32=0;
    for a in upper {
        let b=upper.at_or(rem_or(i+1,length(upper),0),r.zero());
        let d=r.sub(b,a);
        let len=math.hypot(d.x,d.z);
        if error==""&&(!is_finite(len)||len<=eps()) {error="Height prism footprint edges must be distinct";}
        let n=r.point(d.z/len*sign,0f64,-d.x/len*sign);
        let offset=r.dot(n,a);
        let valid=foldl(upper,true,fn(q)=>fn(ok)=>ok&&r.dot(n,q)<=offset+eps());
        if error==""&&(!is_finite(offset)||!valid) {error="Height prism footprint must be convex";}
        planes=planes.push(Face{normal:n,offset:offset,kind:"side",edge:i});
        i=i+1;
    }
    return Prism{planes:planes.freeze(),error:error};
}
pub fn prism(lower:List<r.Point>,upper:List<r.Point>)->Prism {
    if !aligned(lower,upper) {return badPrism("Height prisms need ordered planar caps on one footprint");}
    let ref=reference(upper);
    if math.abs(ref.area)<=eps()||!is_finite(ref.area) {return badPrism("Height prism footprint needs nonzero area");}
    let walls=sides(upper,math.sign(ref.area));
    if walls.error!="" {return walls;}
    let bottom=cap(lower,ref,-1f64,"lower");
    let top=cap(upper,ref,1f64,"upper");
    if !planar(lower,bottom)||!planar(upper,top) {return badPrism("Height prism caps must be planar");}
    return Prism{planes:walls.planes.concat([bottom,top]),error:""};
}

// Swept clearance from the side planes of an inclined extrusion.
record Settings { offset:f64,drift:p.UV,below:f64,above:f64,miterLimit:f64, }
record Wall { a:p.UV,n:p.UV,pad:f64,edge:u32,bevel:Bool, }
record Perimeter { poly:List<p.UV>,planes:List<Wall>,error:String, }
fn reject(message:String)->Perimeter {return Perimeter{poly:[],planes:[],error:message};}
fn area(points:List<p.UV>)->f64 {
    let base=p.get(points,0);
    var total:f64=0f64;
    var i:u32=0;
    for a in points {
        let b=g.next(points,i);
        total=total+(a.x-base.x)*(b.y-base.y)-(a.y-base.y)*(b.x-base.x);
        i=i+1;
    }
    return total;
}
fn pad(n:p.UV,o:Settings)->f64 {
    let speed=g.dot(n,o.drift);
    return o.offset+math.max(0f64,math.max(-o.below*speed,o.above*speed));
}
fn sidesOf(points:List<p.UV>,sign:f64,o:Settings)->Perimeter {
    var edges:Buffer<Wall>=Buffer.empty();
    var error:String="";
    var i:u32=0;
    for a in points {
        let d=g.sub(g.next(points,i),a);
        let length=g.size(d);
        if length<=eps() {error="Perimeter has a repeated vertex";}
        let normal=p.uv(sign*d.y/length,-sign*d.x/length);
        edges=edges.push(Wall{a:a,n:normal,pad:pad(normal,o),edge:i,bevel:false});
        i=i+1;
    }
    return Perimeter{poly:[],planes:edges.freeze(),error:error};
}
fn previous(edges:List<Wall>,i:u32,wall:Wall)->Wall {
    return edges.at_or(if i==0 {length(edges)-1} else {i-1},wall);
}
fn bevels(edges:List<Wall>,sign:f64,o:Settings)->Perimeter {
    var walls:Buffer<Wall>=Buffer.empty();
    var turn:f64=0f64;
    var valid:Bool=true;
    for edge in edges {
        let a=previous(edges,edge.edge,edge).n;
        let b=edge.n;
        let cross=sign*g.cross(a,b);
        let cosine=g.dot(a,b);
        if cross< -eps() || (math.abs(cross)<=eps() && cosine<0f64) {valid=false;}
        turn=turn+math.atan2(math.max(0f64,cross),cosine);
        let sum=g.add(a,b);
        let length=g.size(sum);
        if o.offset!=0f64 && length/2f64<1f64/o.miterLimit {
            let n=p.uv(sum.x/length,sum.y/length);
            walls=walls.push(Wall{..edge,n:n,pad:pad(n,o),bevel:true});
        }
        walls=walls.push(edge);
    }
    if !valid {return reject("Perimeter must be convex");}
    if math.abs(turn-r.tau())>1e-6f64 {return reject("Perimeter must make one convex turn");}
    return Perimeter{poly:[],planes:walls.freeze(),error:""};
}
fn offset(walls:List<Wall>)->Perimeter {
    var poly:Buffer<p.UV>=Buffer.empty();
    var valid:Bool=true;
    var i:u32=0;
    for edge in walls {
        let prior=previous(walls,i,edge);
        let sum=g.add(edge.n,prior.n);
        let delta=g.sub(edge.n,prior.n);
        let cosine=g.dot(sum,sum)/2f64;
        let sine=g.dot(delta,delta)/2f64;
        if cosine<0.0008f64 {valid=false;}
        let d=prior.pad+g.dot(prior.n,g.sub(prior.a,edge.a));
        let normal=(edge.pad+d)/(2f64*cosine);
        let tangent=if sine>eps()*eps() {(edge.pad-d)/(2f64*sine)} else {0f64};
        poly=poly.push(p.uv(edge.a.x+normal*sum.x+tangent*delta.x,edge.a.y+normal*sum.y+tangent*delta.y));
        i=i+1;
    }
    if !valid {return reject("Perimeter offset is too acute");}
    return Perimeter{poly:poly.freeze(),planes:walls,error:""};
}
pub fn perimeter(points:List<p.UV>,o:Settings)->Perimeter {
    let signed=area(points);
    if !is_finite(signed)||math.abs(signed)<eps() {return reject("Perimeter has no finite area");}
    let sign=math.sign(signed);
    let edges=sidesOf(points,sign,o);
    if edges.error!="" {return edges;}
    let walls=bevels(edges.planes,sign,o);
    if walls.error!="" {return walls;}
    return offset(walls.planes);
}

record Projection { points:List<p.UV>,drift:p.UV,valid:Bool, }
fn flatten(q:p.UV,t:r.Transform,drift:p.UV)->p.UV {
    let a=t.axes;
    let y=a.y.x*q.x+a.y.z*q.y;
    return p.uv(t.offset.x+a.x.x*q.x+a.x.z*q.y-drift.x*y,t.offset.z+a.z.x*q.x+a.z.z*q.y-drift.y*y);
}
pub fn incline(points:List<p.UV>,pose:r.Transform)->Projection {
    let axis=r.transpose(pose.axes).y;
    let size=m.len(axis);
    let drift=p.uv(axis.x/axis.y,axis.z/axis.y);
    let valid=is_finite(size)&&axis.y>=eps()&&axis.y>=0.2f64*size;
    return Projection{points:points.map(fn(q)=>flatten(q,pose,drift)),drift:drift,valid:valid};
}
fn distance(w:Wall,q:p.UV,tolerance:f64)->f64 {return g.dot(w.n,g.sub(q,w.a))-w.pad+tolerance;}
fn crossing(a:p.UV,b:p.UV,walls:List<Wall>,tolerance:f64)->Bool {
    var lo:f64=0f64;
    var hi:f64=1f64;
    var possible:Bool=true;
    for w in walls {
        let u=distance(w,a,tolerance);
        let v=distance(w,b,tolerance);
        if u>=0f64&&v>=0f64 {possible=false;}
        if u>=0f64 {lo=math.max(lo,u/(u-v));}
        if v>=0f64 {hi=math.min(hi,u/(u-v));}
        if lo>=hi-eps() {possible=false;}
    }
    return possible;
}
pub fn allows(frame:g.Frame,walls:List<Wall>,guide:List<r.Point>,tolerance:f64)->Bool {
    var a:p.UV=g.vec(g.project(frame,guide.at_or(0,r.zero())));
    var valid:Bool=true;
    for q in guide {
        let b=g.vec(g.project(frame,q));
        if valid&&crossing(a,b,walls,tolerance) {valid=false;}
        a=b;
    }
    return valid;
}
