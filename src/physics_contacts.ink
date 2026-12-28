module StudioPhysicsContacts;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "portworld_core.ink" as core;
import "physics_stamps.ink" as coat;

fn eps()->f64 { return 0.00000001f64; }
fn minus(p:r.Point)->r.Point { return r.scale(p,-1f64); }
fn square(p:r.Point)->f64 { return r.dot(p,p); }
fn min3(a:f64,b:f64,c:f64)->f64 { return r.min(a,r.min(b,c)); }
fn max3(a:f64,b:f64,c:f64)->f64 { return r.max(a,r.max(b,c)); }
fn dim(p:r.Point,i:u32)->f64 { return if i==0 {p.x} else {if i==1 {p.y} else {p.z}}; }
fn pos(p:r.Point)->r.Point { return r.point(r.max(0f64,p.x),r.max(0f64,p.y),r.max(0f64,p.z)); }
fn unit(p:r.Point)->r.Point { return g.norm(p,r.point(0f64,1f64,0f64)); }

pub fn tangent(velocity:r.Point,axis:r.Point)->r.Point { return g.mad(velocity,axis,-r.dot(velocity,axis)); }
pub fn axis(velocity:r.Point)->r.Point { return unit(velocity); }
pub fn basis(axis:r.Point,heading:r.Point)->r.Matrix {
    let back=minus(g.norm(tangent(heading,axis),g.perp(axis)));
    return g.cols(unit(r.cross(axis,back)),axis,back);
}
pub fn turn(from:r.Point,to:r.Point,fraction:f64)->r.Matrix {
    let cross=r.cross(from,to);
    let len=g.len(cross);
    let cos=g.clamp(r.dot(from,to),-1f64,1f64);
    if len>eps() { return g.rot(r.scale(cross,1f64/len),g.atan2(len,cos)*fraction); }
    return if cos<0f64 {g.rot(g.perp(from),r.pi()*fraction)} else {r.identity()};
}
pub fn inertial(acceleration:r.Point,omega:r.Point,velocity:r.Point)->r.Point {
    return g.mad(acceleration,r.cross(omega,velocity),-2f64);
}
pub fn advance(gravity:r.Point,omega:r.Point,velocity:r.Point,seconds:f64,force:r.Point)->r.Point {
    let acceleration=r.add(gravity,force);
    let angular=g.len(omega);
    if angular<eps() { return g.mad(velocity,acceleration,seconds); }
    let half=g.mad(velocity,acceleration,seconds*0.5f64);
    let rot=g.rot(r.scale(omega,1f64/angular),-2f64*angular*seconds);
    return g.mad(r.apply(rot,half),acceleration,seconds*0.5f64);
}
record Surface { hit:Bool, normal:r.Point, point:r.Point, }
pub fn trace(p:r.Point,axis:r.Point,grad:r.Point,d:f64)->Surface {
    let normal=g.norm(grad,minus(axis));
    return Surface{hit:r.dot(normal,axis)< -eps(),normal:normal,point:g.mad(p,normal,-d)};
}

pub fn segment_at(p:r.Point,a:r.Point,b:r.Point)->f64 {
    let step=r.sub(b,a);
    let size=square(step);
    return if size==0f64 { 0f64 } else { r.sat(r.dot(r.sub(p,a),step)/size) };
}
fn closest(p:r.Point,a:r.Point,b:r.Point)->r.Point { return g.mad(a,r.sub(b,a),segment_at(p,a,b)); }
pub fn capsule_distance(p:r.Point,a:r.Point,b:r.Point,radius:f64)->f64 { return g.dist(p,closest(p,a,b))-radius; }
record Pair { a:r.Point,b:r.Point,d2:f64, }
fn pair(a:r.Point,b:r.Point)->Pair { return Pair{a:a,b:b,d2:square(r.sub(a,b))}; }
record System {aa:f64,bb:f64,ab:f64,av:f64,bv:f64,det:f64,}
fn coefficients(a:r.Point,b:r.Point,v:r.Point)->System {
    return System{aa:square(a),bb:square(b),ab:r.dot(a,b),av:r.dot(a,v),bv:r.dot(b,v),det:square(r.cross(a,b))};
}
fn intersecting(p:r.Point,q:r.Point,a:r.Point,b:r.Point,k:System)->Pair {
    let first=if k.det>1e-14f64*k.aa*k.bb {r.sat((k.ab*k.bv-k.bb*k.av)/k.det)} else {0f64};
    let t=if k.bb==0f64 {0f64} else {r.sat((k.ab*first+k.bv)/k.bb)};
    let u=if k.aa==0f64 {0f64} else {r.sat((k.ab*t-k.av)/k.aa)};
    return pair(g.mad(p,a,u),g.mad(q,b,t));
}
pub fn segments(p:r.Point,q:r.Point,r0:r.Point,s:r.Point)->Pair {
    let a=r.sub(q,p);
    let b=r.sub(s,r0);
    return intersecting(p,r0,a,b,coefficients(a,b,r.sub(p,r0)));
}
record Nearest { p:r.Point, d2:f64, inside:Bool, i:u32, }
fn edge(old:Nearest,a:r.Point,b:r.Point,q:r.Point,n:r.Point)->Nearest {
    let v=closest(q,a,b);
    let here=square(r.sub(v,q));
    let inside=old.inside && r.dot(r.cross(r.sub(b,a),r.sub(q,a)),n)>= -eps();
    if old.i==0 || here<old.d2 {return Nearest{p:v,d2:here,inside:inside,i:old.i+1};}
    return Nearest{..old,inside:inside,i:old.i+1};
}
pub fn near_face(p:r.Point,vertices:List<r.Point>,n:r.Point)->Pair {
    let origin=vertices.at_or(0,r.zero());
    let q=g.mad(p,n,-r.dot(n,r.sub(p,origin)));
    let empty=Nearest{p:q,d2:0f64,inside:true,i:0};
    let best=foldl(vertices,empty,fn(a)=>fn(state)=>edge(state,a,vertices.at_or(state.i+1,origin),q,n));
    return pair(p,if best.inside {q} else {best.p});
}

record Ray { hit:Bool, t:f64, point:r.Point, normal:r.Point, }
fn miss()->Ray { return Ray{hit:false,t:0f64,point:r.zero(),normal:r.zero()}; }
record Cylinder { a:r.Point, b:r.Point, axial:f64, along:f64, len:f64, radius:f64, }
fn intersect(c:Cylinder,from:r.Point,dir:r.Point,span:f64,start:r.Point,tangent:r.Point,cap:u32,best:Ray)->Ray {
    let a=square(tangent);
    let b=r.dot(start,tangent);
    let disc=b*b-a*(square(start)-c.radius*c.radius);
    if a<=eps()*eps() || disc<0f64 {return best;}
    let t=(-b-sqrt(disc))/a;
    if t< -eps() || t>span+eps() || (best.hit && t>=best.t) {return best;}
    let v=c.axial+c.along*t;
    if cap==0 && (v< -eps() || v>c.len+eps()) {return best;}
    if cap==1 && c.len>eps() && v>eps() {return best;}
    if cap==2 && v<c.len-eps() {return best;}
    let p=g.mad(from,dir,r.max(0f64,t));
    let n=unit(r.sub(p,closest(p,c.a,c.b)));
    if r.dot(n,dir)>= -eps() {return best;}
    return Ray{hit:true,t:r.max(0f64,t),point:p,normal:n};
}
pub fn ray_capsule(a:r.Point,b:r.Point,radius:f64,from:r.Point,dir:r.Point,span:f64)->Ray {
    let d=r.sub(b,a);
    let size=g.len(d);
    let axis=if size>0f64 {r.scale(d,1f64/size)} else {r.point(1f64,0f64,0f64)};
    let v=r.sub(from,a);
    let c=Cylinder{a:a,b:b,radius:radius,len:size,axial:r.dot(v,axis),along:r.dot(dir,axis)};
    var best:Ray=miss();
    if size>eps() {best=intersect(c,from,dir,span,tangent(v,axis),tangent(dir,axis),0,best);}
    best=intersect(c,from,dir,span,v,dir,1,best);
    if size>eps() {best=intersect(c,from,dir,span,r.sub(from,b),dir,2,best);}
    return best;
}
record Plane { p:r.Point, n:r.Point, }
record Clip { lo:f64,hi:f64,normal:r.Point,valid:Bool, }
fn plane_clip(old:Clip,f:Plane,from:r.Point,dir:r.Point)->Clip {
    if !old.valid {return old;}
    let den=r.dot(f.n,dir);
    let off=r.dot(f.n,r.sub(f.p,from));
    if g.abs(den)<eps() {return Clip{..old,valid:off>=0f64};}
    let t=off/den;
    let nearer=den<0f64 && t>=old.lo;
    let lo=if nearer {t} else {old.lo};
    let hi=if den>0f64 {r.min(old.hi,t)} else {old.hi};
    return Clip{valid:lo<=hi,lo:lo,hi:hi,normal:if nearer {f.n} else {old.normal}};
}
pub fn clip_ray(planes:List<Plane>,from:r.Point,dir:r.Point,span:f64)->Ray {
    let start=Clip{lo:0f64,hi:span,normal:r.zero(),valid:true};
    let q=foldl(planes,start,fn(f)=>fn(old)=>plane_clip(old,f,from,dir));
    return Ray{hit:q.valid,t:q.lo,normal:q.normal,point:g.mad(from,dir,q.lo)};
}
pub fn plane_distance(planes:List<Plane>,p:r.Point)->f64 {
    let first=planes.at_or(0,Plane{p:r.zero(),n:r.zero()});
    return foldl(planes,r.dot(first.n,r.sub(p,first.p)),fn(f)=>fn(best)=>r.max(best,r.dot(f.n,r.sub(p,f.p))));
}

record Interval { lo:f64, hi:f64, }
fn extend(old:Interval,v:f64)->Interval {return Interval{lo:r.min(old.lo,v),hi:r.max(old.hi,v)};}
pub fn projection(vertices:List<r.Point>,radius:f64,n:r.Point,slide:f64)->Interval {
    let first=r.dot(vertices.at_or(0,r.zero()),n);
    let q=foldl(vertices,Interval{lo:first,hi:first},fn(p)=>fn(state)=>extend(state,r.dot(p,n)));
    return Interval{lo:q.lo-radius+slide,hi:q.hi+radius+slide};
}
record Gap { gap:f64,normal:r.Point, }
pub fn separation(a:List<r.Point>,b:List<r.Point>,ra:f64,rb:f64,n:r.Point,offset:r.Point)->Gap {
    let left=projection(a,ra,n,r.dot(offset,n));
    let right=projection(b,rb,n,0f64);
    let front=right.lo-left.hi;
    let back=left.lo-right.hi;
    return if front>=back {Gap{gap:front,normal:n}} else {Gap{gap:back,normal:minus(n)}};
}
pub fn radial(pair:Pair,radius:f64,u:r.Point,v:r.Point)->Gap {
    let gap=sqrt(pair.d2);
    if gap>eps() {return Gap{gap:gap-radius,normal:r.scale(r.sub(pair.b,pair.a),1f64/gap)};}
    let cross=r.cross(u,v);
    if g.len(cross)>eps() {return Gap{gap:-radius,normal:unit(cross)};}
    let normal=if square(u)>0f64 {g.perp(u)} else {if square(v)>0f64 {g.perp(v)} else {r.point(1f64,0f64,0f64)}};
    return Gap{gap:-radius,normal:normal};
}
pub fn box_distance(p:r.Point,half:r.Point)->f64 {
    let d=r.point(g.abs(p.x)-half.x,g.abs(p.y)-half.y,g.abs(p.z)-half.z);
    return g.len(pos(d))+r.min(max3(d.x,d.y,d.z),0f64);
}
fn clip_axis(old:Clip,i:u32,rot:r.Matrix,half:r.Point,from:r.Point,dir:r.Point)->Clip {
    if !old.valid {return old;}
    let d=dim(dir,i);
    let h=dim(half,i);
    let v=dim(from,i);
    if g.abs(d)<0.0000000001f64 {return Clip{..old,valid:g.abs(v)<=h};}
    let a=(-h-v)/d;
    let b=(h-v)/d;
    let enter=r.max(old.lo,r.min(a,b));
    let leave=r.min(old.hi,r.max(a,b));
    let sign=if d>0f64 {-1f64} else {1f64};
    let normal=r.point(dim(rot.x,i)*sign,dim(rot.y,i)*sign,dim(rot.z,i)*sign);
    return Clip{valid:enter<=leave,normal:if r.min(a,b)>=old.lo {normal} else {old.normal},lo:enter,hi:leave};
}
pub fn box_column(rotation:r.Matrix,position:r.Point,half:r.Point,start:r.Point,low:f64)->Ray {
    let inv=r.transpose(rotation);
    let from=r.apply(inv,r.sub(start,position));
    let dir=r.apply(inv,r.point(0f64,-1f64,0f64));
    let initial=Clip{valid:true,lo:0f64,hi:start.y-low,normal:r.zero()};
    let q=repeat(3,initial,fn(i)=>fn(old)=>clip_axis(old,i,rotation,half,from,dir));
    return Ray{hit:q.valid && square(q.normal)>0f64,t:q.lo,point:r.point(start.x,start.y-q.lo,start.z),normal:q.normal};
}

// Contact impulses share the normal velocity by inverse mass and move
// penetrating bodies apart before the next event is considered.
record Response { speed:f64,impulse:f64,va:r.Point,vb:r.Point,da:r.Point,db:r.Point, }
pub fn response(va:r.Point,vb:r.Point,wa:f64,wb:f64,n:r.Point,depth:f64)->Response {
    let denom=wa+wb;
    let speed=r.dot(r.sub(va,vb),n);
    if denom<=0f64 {return Response{speed:0f64,impulse:0f64,va:va,vb:vb,da:r.zero(),db:r.zero()};}
    let approaching=if speed>eps() {speed} else {0f64};
    return Response{speed:speed,impulse:approaching/denom,
        va:g.mad(va,n,-approaching*wa/denom),vb:g.mad(vb,n,approaching*wb/denom),
        da:r.scale(n,-depth*wa/denom),db:r.scale(n,depth*wb/denom)};
}
pub fn floor_time(gap:f64,vy:f64,duration:f64)->f64 {
    if duration==0f64 {return if gap>eps() {-1f64} else {0f64};}
    let delta=vy*duration;
    if delta>= -eps() || gap+delta>eps() {return -1f64;}
    return r.sat(gap/(-delta));
}
pub fn contact_velocity(v:r.Point,spin:r.Point,at:r.Point,center:r.Point)->r.Point {
    return r.add(v,r.cross(spin,r.sub(at,center)));
}

record Triangle {a:r.Point,u:r.Point,v:r.Point,cross:r.Point,normal:r.Point,lift:f64,valid:Bool,}
pub fn triangle(a:r.Point,b:r.Point,c:r.Point,radius:f64)->Triangle {
    let u=r.sub(b,a);
    let v=r.sub(c,a);
    let cross=r.cross(u,v);
    let n=if cross.y>0f64 {unit(cross)} else {unit(minus(cross))};
    let valid=g.abs(cross.y)>0.0000001f64 && n.y>=0.25f64;
    return Triangle{a:a,u:u,v:v,cross:cross,normal:n,lift:if valid {radius/n.y} else {0f64},valid:valid};
}
record Seat {hit:Bool,p:r.Point,weights:r.Point,time:f64,gap:f64,}
fn empty_seat()->Seat {return Seat{hit:false,p:r.zero(),weights:r.zero(),time:0f64,gap:0f64};}
fn seat(q:Triangle,p:r.Point,time:f64,gap:f64)->Seat {
    if !q.valid {return empty_seat();}
    let x=p.x-q.a.x;
    let z=p.z-q.a.z;
    let b=(q.v.x*z-q.v.z*x)/q.cross.y;
    let c=(q.u.z*x-q.u.x*z)/q.cross.y;
    let d=1f64-b-c;
    if min3(b,c,d)< -0.0000001f64 {return empty_seat();}
    let w=pos(r.point(d,b,c));
    let blend=g.divide(w,w.x+w.y+w.z);
    let y=q.a.y+q.u.y*blend.y+q.v.y*blend.z+q.lift;
    return Seat{hit:true,p:r.point(p.x,y,p.z),weights:blend,time:time,gap:gap};
}
pub fn cloth_column(q:Triangle,x:f64,z:f64)->Seat {return seat(q,r.point(x,0f64,z),0f64,0f64);}
pub fn cloth_sweep(q:Triangle,start:r.Point,delta:r.Point,radius:f64,skin:f64)->Seat {
    if !q.valid {return empty_seat();}
    let e=0.0000001f64;
    let gap=r.dot(q.normal,r.sub(start,q.a))-radius;
    let approach= -r.dot(q.normal,delta);
    if skin==0f64 {
        if approach<=e || gap< -e || gap>approach+e {return empty_seat();}
        let time=r.sat(gap/approach);
        return seat(q,g.mad(start,delta,time),time,gap);
    }
    if gap>e || gap< -skin*q.normal.y {return empty_seat();}
    return seat(q,start,0f64,gap);
}

// pu42-world-fabric-contact.js. Face numbers remain stable after a cut.
// Strands retain their original XPBD link indices, including gaps for bends.
record Cell {index:u32,a:u32,b:u32,c:u32,live:Bool,}
record Fabric {
    id:String,entity:String,material:String,kind:String,support:Bool,radius:f64,
    points:List<r.Point>,faces:List<Cell>,strands:List<Cell>,water:List<f64>,style:String,look:List<u32>,
    chart:coat.Chart,uvs:List<coat.UV>,
}
record Hit {
    hit:Bool,shape:String,entity:String,material:String,face:Bool,index:u32,
    point:r.Point,normal:r.Point,nodes:List<u32>,weights:List<f64>,time:f64,gap:f64,
}
pub fn absent()->Hit {
    return Hit{hit:false,shape:"",entity:"",material:"",face:false,index:0,point:r.zero(),
        normal:r.zero(),nodes:[],weights:[],time:0f64,gap:0f64};
}
fn panel(s:Fabric,f:Cell)->Triangle {
    return triangle(s.points.at_or(f.a,r.zero()),s.points.at_or(f.b,r.zero()),s.points.at_or(f.c,r.zero()),s.radius);
}
fn seated(s:Fabric,f:Cell,row:Seat,n:r.Point)->Hit {
    let w=row.weights;
    return Hit{hit:true,shape:s.id,entity:s.entity,material:s.material,face:true,index:f.index,
        point:row.p,normal:n,nodes:[f.a,f.b,f.c],weights:[w.x,w.y,w.z],time:row.time,gap:row.gap};
}
fn strand(s:Fabric,edge:Cell,origin:r.Point,low:f64)->Hit {
    let a=s.points.at_or(edge.a,r.zero());
    let b=s.points.at_or(edge.b,r.zero());
    let ray=ray_capsule(a,b,s.radius,origin,r.point(0f64,-1f64,0f64),origin.y-low);
    if !ray.hit || ray.normal.y<0.25f64 {return absent();}
    let t=segment_at(ray.point,a,b);
    return Hit{..absent(),hit:true,shape:s.id,entity:s.entity,material:s.material,index:edge.index,
        point:ray.point,normal:ray.normal,nodes:[edge.a,edge.b],weights:[1f64-t,t]};
}
// columns uses localeCompare on the ASCII world identifiers. Punctuation
// precedes digits, and case only breaks ties after the entire base name.
fn primary(c:u32)->u32 {
    if c==95 {return 1;}
    return if c>=65 && c<=90 {c+32} else {c};
}
record Order {rank:u32,tie:u32,}
fn compareName(a:u32,b:u32,prev:Order)->Order {
    let x=primary(a);
    let y=primary(b);
    if x!=y {return Order{..prev,rank:if x<y {1} else {2}};}
    if a!=b && prev.tie==0 {return Order{..prev,tie:if a>b {1} else {2}};}
    return prev;
}
fn nameBefore(a:String,b:String)->Bool {
    let start=Order{rank:0,tie:0};
    let n=string_byte_len(a);
    let k=string_byte_len(b);
    let q=repeat_until(if n<k {n} else {k},start,fn(order)=>order.rank!=0,fn(i)=>fn(order)=>
        compareName(core.byte_at(a,i),core.byte_at(b,i),order));
    if q.rank!=0 {return q.rank==1;}
    return if n==k {q.tie==1} else {n<k};
}
fn precedes(a:Hit,b:Hit)->Bool {
    if a.point.y!=b.point.y {return a.point.y>b.point.y;}
    if a.shape!=b.shape {return nameBefore(a.shape,b.shape);}
    return a.index<b.index;
}
pub fn floorHit(p:r.Point,y:f64)->Hit {
    return Hit{..absent(),hit:true,shape:"ground",material:"ground",
        point:r.point(p.x,y,p.z),normal:r.point(0f64,1f64,0f64)};
}
pub fn insert(rows:List<Hit>,h:Hit)->List<Hit> {
    if !h.hit {return rows;}
    var added:Bool=false;
    var sorted:Buffer<Hit>=Buffer.empty();
    for row in rows {
        if !added && precedes(h,row) {sorted=sorted.push(h);added=true;}
        sorted=sorted.push(row);
    }
    if !added {sorted=sorted.push(h);}
    return sorted.freeze();
}
// The spatial query expands the probe by a world-space epsilon before
// applying a second tolerance to barycentric coordinates.
fn overlap(a:f64,b:f64,c:f64,lo:f64,hi:f64)->Bool {
    return min3(a,b,c)<=hi+0.0000001f64 && max3(a,b,c)>=lo-0.0000001f64;
}
fn overlaps(q:Triangle,start:r.Point,end:r.Point,skin:f64)->Bool {
    if !q.valid {return false;}
    let a=q.a;
    let b=r.add(a,q.u);
    let c=r.add(a,q.v);
    return overlap(a.x,b.x,c.x,r.min(start.x,end.x),r.max(start.x,end.x)) &&
        overlap(a.z,b.z,c.z,r.min(start.z,end.z),r.max(start.z,end.z)) &&
        overlap(a.y+q.lift,b.y+q.lift,c.y+q.lift,r.min(start.y,end.y),r.max(start.y,end.y)+skin);
}
fn under(rows:List<Hit>,s:Fabric,origin:r.Point,low:f64)->List<Hit> {
    var hits:List<Hit>=rows;
    let end=r.point(origin.x,low,origin.z);
    for f in s.faces {
        if f.live {
            let q=panel(s,f);
            let row=if overlaps(q,origin,end,0f64) {cloth_column(q,origin.x,origin.z)} else {empty_seat()};
            if row.hit && row.p.y>=low && row.p.y<=origin.y {hits=insert(hits,seated(s,f,row,q.normal));}
        }
    }
    if s.kind=="rope" {
        for edge in s.strands {if edge.live {hits=insert(hits,strand(s,edge,origin,low));}}
    }
    return hits;
}
// KIT.world.fabricContact.columns
pub fn columns(surfaces:List<Fabric>,x:f64,z:f64,low:f64,high:f64,exclude:String)->List<Hit> {
    var result:List<Hit>=[];
    let origin=r.point(x,high,z);
    for s in surfaces {
        if s.support && s.id!=exclude && s.entity!=exclude {result=under(result,s,origin,low);}
    }
    return result;
}
fn sooner(best:Hit,found:Hit)->Bool {
    if !best.hit || best.time!=found.time {return !best.hit || found.time<best.time;}
    if best.gap!=found.gap {return found.gap<best.gap;}
    if best.shape!=found.shape {return core.before_name(found.shape,best.shape);}
    return found.index<best.index;
}
fn across(first:Hit,s:Fabric,start:r.Point,delta:r.Point,skin:f64)->Hit {
    var best:Hit=first;
    let end=r.add(start,delta);
    for f in s.faces {
        if f.live {
            let q=panel(s,f);
            let row=if overlaps(q,start,end,skin) {cloth_sweep(q,start,delta,s.radius,skin)} else {empty_seat()};
            if row.hit {
                let candidate=seated(s,f,row,minus(q.normal));
                if sooner(best,candidate) {best=candidate;}
            }
        }
    }
    return best;
}
// A sweep enters the upper side of a panel. An overlap with nonzero
// skin admits shallow penetration only. Rope columns do not catch crates.
// KIT.world.fabricContact.sweep
pub fn sweep(surfaces:List<Fabric>,start:r.Point,delta:r.Point,skin:f64)->Hit {
    var best:Hit=absent();
    for s in surfaces {if s.support {best=across(best,s,start,delta,skin);}}
    return best;
}

// pu41-world-contact-motion.js, free-body fabric pass. Position and half
// are the center and half-extents of the world AABB, after rotation.
// Velocity is the root translation after gravity and drag. Caller supplies
// the same snapshot of fabric for settling and the remaining travel.
record Body {id:String,position:r.Point,half:r.Point,velocity:r.Point,angular:r.Point,mass:f64,}
record Impact {seat:Hit,at:f64,speed:f64,impulse:r.Point,slip:r.Point,settling:Bool,}
record Passage {body:Body,impacts:List<Impact>,remaining:f64,limited:Bool,}
fn bottom(body:Body)->r.Point {
    return r.point(body.position.x,body.position.y-body.half.y,body.position.z);
}
fn move(body:Body,seconds:f64)->Body {
    return Body{..body,position:g.mad(body.position,body.velocity,seconds)};
}
fn adjust(path:Passage,h:Hit,dt:f64,settling:Bool)->Passage {
    let body=path.body;
    let depth=if settling && h.gap< -eps() {-h.gap} else {0f64};
    let fixed=response(body.velocity,r.zero(),1f64/body.mass,0f64,h.normal,depth);
    let next=Body{..body,velocity:fixed.va,position:r.add(body.position,fixed.da)};
    if fixed.speed<=eps() {return Passage{..path,body:next};}
    let v=contact_velocity(body.velocity,body.angular,h.point,body.position);
    let impulse=r.scale(h.normal,fixed.speed*body.mass);
    let impact=Impact{seat:h,at:if dt>0f64 {1f64-path.remaining/dt} else {0f64},speed:fixed.speed,
        impulse:impulse,slip:tangent(v,h.normal),settling:settling};
    return Passage{..path,body:next,impacts:path.impacts.concat([impact])};
}
fn cleanup(mesh:List<Fabric>,path:Passage,dt:f64,iterations:u32)->Passage {
    let skin=r.min(0.12f64,path.body.half.y);
    return repeat_until(iterations,path,fn(q)=>q.limited,fn(i)=>fn(q)=>settleOnce(mesh,q,dt,skin));
}
fn settleOnce(mesh:List<Fabric>,path:Passage,dt:f64,skin:f64)->Passage {
    let h=sweep(mesh,bottom(path.body),r.zero(),skin);
    if !h.hit || (h.gap>= -eps() && r.dot(path.body.velocity,h.normal)<=eps()) {
        return Passage{..path,limited:true};
    }
    return adjust(path,h,dt,true);
}
pub fn settleFabric(mesh:List<Fabric>,body:Body,iterations:u32)->Passage {
    let start=Passage{body:body,impacts:[],remaining:0f64,limited:false};
    let result=cleanup(mesh,start,0f64,iterations);
    return Passage{..result,limited:false};
}
fn travel(mesh:List<Fabric>,path:Passage,dt:f64,iterations:u32)->Passage {
    let v=path.body.velocity;
    let h=sweep(mesh,bottom(path.body),r.scale(v,path.remaining),0f64);
    if !h.hit {return Passage{..path,body:move(path.body,path.remaining),remaining:0f64};}
    let elapsed=h.time*path.remaining;
    let at=Passage{..path,body:move(path.body,elapsed),remaining:path.remaining-elapsed};
    let settled=cleanup(mesh,adjust(at,h,dt,false),dt,iterations);
    return Passage{..settled,limited:false};
}
pub fn sweepFabric(mesh:List<Fabric>,body:Body,dt:f64,iterations:u32)->Passage {
    let start=Passage{body:body,impacts:[],remaining:dt,limited:false};
    let result=repeat_until(64,start,fn(q)=>q.remaining<=eps(),fn(i)=>fn(q)=>travel(mesh,q,dt,iterations));
    return Passage{..result,limited:result.remaining>eps()};
}

// pu60-world-gravity. A local frame can be sampled separately at the
// centre of mass, wheel or sail, and again after travelling for alignment.
record Gravity {acceleration:r.Point,angularVelocity:r.Point,up:r.Point,buoyancy:f64,}
pub fn frame(a:r.Point)->Gravity {
    return Gravity{acceleration:a,angularVelocity:r.zero(),up:unit(minus(a)),buoyancy:1f64};
}
pub fn normalize(a:r.Point,omega:r.Point,axis:Option<r.Point>,buoyancy:f64)->Result<Gravity,String> {
    if !coat.finiteVector(a) || !coat.finiteVector(omega) || !(buoyancy>=0f64 && buoyancy<=1000f64) {
        return Err("Invalid gravity frame");
    }
    let n=axis.fold(fn(p)=>p,fn(u)=>frame(a).up);
    if !(g.len(n)>eps()) || max3(g.abs(n.x),g.abs(n.y),g.abs(n.z))>1e6f64 || !coat.finiteVector(n) {
        return Err("Invalid gravity axis");
    }
    return Ok(Gravity{acceleration:a,angularVelocity:omega,up:unit(n),buoyancy:buoyancy});
}
fn difference(clearance:fn(r.Point)->f64,p:r.Point,step:r.Point)->f64 {
    return clearance(r.add(p,step))-clearance(r.sub(p,step));
}
record March {t:f64,d:f64,}
fn stride(t:f64,d:f64)->March {
    if !is_finite(d) || d<=0.00002f64 {return March{t:t,d:d};}
    return March{t:t+r.max(0.00001f64,d*0.82f64),d:d};
}
pub fn gravityRay(clearance:fn(r.Point)->f64,origin:r.Point,axis:r.Point,distance:f64)->Surface {
    let skin=0.00002f64;
    let initial=March{t:0f64,d:1f64};
    let q=repeat_until(160,initial,fn(a)=>a.t>distance+skin || !(a.d>skin) || !is_finite(a.d),
        fn(i)=>fn(a)=>stride(a.t,clearance(g.mad(origin,axis,r.min(distance,a.t)))));
    if !(q.d>= -0.003f64 && q.d<=skin) {return Surface{hit:false,point:r.zero(),normal:r.zero()};}
    let p=g.mad(origin,axis,r.min(distance,q.t));
    let x=difference(clearance,p,r.point(skin,0f64,0f64));
    let y=difference(clearance,p,r.point(0f64,skin,0f64));
    let z=difference(clearance,p,r.point(0f64,0f64,skin));
    return trace(p,axis,r.point(x,y,z),q.d);
}

record Field {
    kind:String,acceleration:r.Point,angularVelocity:r.Point,up:Option<r.Point>,buoyancy:f64,
    center:r.Point,strength:f64,radius:f64,inverseSquare:Bool,outward:Bool,axis:r.Point,omega:f64,coriolis:Bool,
}
pub fn uniform(a:r.Point)->Field {
    return Field{kind:"uniform",acceleration:a,angularVelocity:r.zero(),up:None,buoyancy:1f64,center:r.zero(),
        strength:9.81f64,radius:1f64,inverseSquare:false,outward:false,axis:r.point(0f64,0f64,-1f64),omega:1f64,coriolis:true};
}
fn bounded(p:r.Point)->Bool {return coat.finiteVector(p) && max3(g.abs(p.x),g.abs(p.y),g.abs(p.z))<=1e6f64;}
pub fn validField(f:Field)->Bool {
    let check=normalize(f.acceleration,f.angularVelocity,f.up,f.buoyancy);
    if !check.fold(fn(q)=>true,fn(e)=>false) {return false;}
    if f.kind=="uniform" {return true;}
    if !bounded(f.center) {return false;}
    if f.kind=="radial" {return f.strength>=0f64 && f.strength<=10000f64 && f.radius>=0.001f64 && f.radius<=10000f64;}
    return f.kind=="rotation" && bounded(f.axis) && g.len(f.axis)>eps() && f.omega>= -30f64 && f.omega<=30f64;
}
fn radialField(f:Field,v:r.Point)->Gravity {
    let down=r.scale(g.norm(v,r.zero()),if f.outward {1f64} else {-1f64});
    let ratio=f.radius/r.max(f.radius,g.len(v));
    let strength=if f.inverseSquare {f.strength*ratio*ratio} else {f.strength};
    return Gravity{acceleration:r.scale(down,strength),angularVelocity:r.zero(),up:unit(minus(down)),buoyancy:f.buoyancy};
}
fn rotatingField(f:Field,v:r.Point)->Gravity {
    let axis=unit(f.axis);
    let offset=tangent(v,axis);
    let spin=if f.coriolis {r.scale(axis,f.omega)} else {r.zero()};
    return Gravity{acceleration:r.scale(offset,f.omega*f.omega),angularVelocity:spin,up:unit(minus(offset)),buoyancy:f.buoyancy};
}
pub fn sampleField(f:Field,p:r.Point)->Gravity {
    let offset=r.sub(p,f.center);
    let base=Gravity{..frame(f.acceleration),angularVelocity:f.angularVelocity,buoyancy:f.buoyancy};
    let q=if f.kind=="radial" {radialField(f,offset)} else {if f.kind=="rotation" {rotatingField(f,offset)} else {base}};
    return Gravity{..q,up:f.up.fold(fn(n)=>unit(n),fn(u)=>q.up)};
}
