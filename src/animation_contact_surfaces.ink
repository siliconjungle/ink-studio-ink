module StudioAnimationContactSurfaces;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "animation_puppet.ink" as puppet;
import "animation_contacts.ink" as anchors;
import "animation_deform.ink" as deform;

record Swing {axis:r.Point,radians:f64,}
record Support {active:Bool,rotation:r.Matrix,spent:f64,degrees:f64,}
record Rotation {active:Bool,rotation:r.Matrix,}

pub fn direction(axis:r.Point)->Bool {
    let lengthOfAxis=m.len(axis);
    return is_finite(lengthOfAxis)&&lengthOfAxis>1e-8f64;
}
pub fn normalize(axis:r.Point)->r.Point {return m.unit(axis);}
pub fn hit_valid(distance:f64,limit:f64)->Bool {
    return is_finite(distance)&&distance>=0f64&&distance<=limit+1e-5f64;
}
pub fn outward(normal:r.Point,axis:r.Point)->r.Point {
    let n=m.unit(normal);
    return if r.dot(n,axis)>0f64 {r.scale(n,-1f64)} else {n};
}
pub fn normal(linear:r.Matrix,local:r.Point)->r.Point {
    return m.unit(r.apply(r.transpose(m.inv(linear)),local));
}
pub fn product(a:r.Matrix,b:r.Matrix)->r.Matrix {return r.multiply(a,b);}
pub fn relative(desired:r.Matrix,current:r.Matrix)->r.Matrix {return r.multiply(desired,r.transpose(current));}
fn swing(a:r.Point,b:r.Point,limit:f64)->Swing {
    let axis=r.cross(a,b);
    let angle=math.min(limit,math.atan2(m.len(axis),r.dot(a,b)));
    return Swing{axis:m.norm(axis,m.perp(a)),radians:angle};
}

pub fn pressure(shoulder:r.Point,elbow:r.Point,finger:r.Point,target:r.Point,weight:f64)->f64 {
    let reach=m.dist(shoulder,elbow)+m.dist(elbow,finger);
    return r.smooth((m.dist(shoulder,target)/math.max(reach,1e-8f64)-0.82f64)/0.23f64)*weight;
}
pub fn support(origin:r.Point,shoulder:r.Point,target:r.Point,maximum:f64,weight:f64,force:f64,spent:f64)->Support {
    let a=r.sub(shoulder,origin);
    let b=r.sub(target,origin);
    let skip=Support{active:false,rotation:r.identity(),spent:spent,degrees:0f64};
    if m.len(a)<1e-8f64||m.len(b)<1e-8f64 {return skip;}
    let limit=math.min(maximum*weight*force,maximum-spent);
    if limit<=1e-7f64 {return skip;}
    let delta=swing(m.unit(a),m.unit(b),limit);
    if delta.radians<=1e-7f64 {return skip;}
    return Support{active:true,rotation:m.rot(delta.axis,delta.radians),
        spent:spent+delta.radians,degrees:delta.radians*180f64/r.pi()};
}
pub fn tilt(actual:r.Point,target:r.Point,strength:f64,weight:f64)->r.Matrix {
    let delta=swing(actual,target,r.pi());
    return m.rot(delta.axis,delta.radians*(strength*weight));
}
pub fn wrist(goal:r.Point,tilt:r.Matrix,end:r.Point,pivot:r.Point)->r.Point {
    return r.sub(goal,r.apply(tilt,r.sub(end,pivot)));
}
// A lower segment that is also the effector can only twist around its
// solved length. The projection removes normal components along that axis.
pub fn twist(end:r.Point,pivot:r.Point,actual:r.Point,target:r.Point,strength:f64,weight:f64)->Rotation {
    let along=r.sub(end,pivot);
    if m.len(along)<1e-8f64 {return Rotation{active:true,rotation:tilt(actual,target,strength,weight)};}
    let axis=m.unit(along);
    let a=m.mad(actual,axis,-r.dot(axis,actual));
    let b=m.mad(target,axis,-r.dot(axis,target));
    if m.len(a)<=1e-8f64||m.len(b)<=1e-8f64 {return Rotation{active:false,rotation:r.identity()};}
    let radians=math.atan2(r.dot(r.cross(a,b),axis),r.dot(a,b))*strength*weight;
    return Rotation{active:true,rotation:m.rot(axis,radians)};
}

record Hit {point:r.Point,normal:r.Point,distance:f64,surface:Option<String>,owner:Option<String>,}
record Capture {origin:r.Point,direction:r.Point,distance:f64,label:String,hit:Option<Hit>,}
fn finite(p:r.Point)->Bool {return is_finite(p.x)&&is_finite(p.y)&&is_finite(p.z);}
fn captureHit(c:Capture,h:Hit)->Result<Capture,String> {
    if !finite(h.point)||!direction(h.normal)||!hit_valid(h.distance,c.distance) {return Err("Invalid surface intersection");}
    return Ok(Capture{..c,hit:Some(Hit{..h,normal:outward(h.normal,c.direction)})});
}
pub fn project(origin:r.Point,ray:r.Point,distance:f64,label:String,raycast:fn(r.Point,r.Point,f64)->Option<Hit>)->Result<Capture,String> {
    if !finite(origin)||!direction(ray)||!is_finite(distance)||distance<=0f64 {return Err("Invalid surface ray");}
    let c=Capture{origin:origin,direction:normalize(ray),distance:distance,label:label,hit:None};
    return raycast(origin,c.direction,distance).fold(fn(h)=>captureHit(c,h),fn(unit)=>Ok(c));
}

// World transforms of a solved puppet. Joint pivots and contact tips are
// expressed in deformed rest space. Keep the tip's derivative separately
// so the same capture works with a rigid sole or a procedural foot map.
record Link {parent:u32,pivot:r.Point,world:r.Transform,}
record Tip {point:r.Point,jacobian:r.Matrix,}
record Chain {upper:u32,lower:u32,pole:Option<r.Point>,}
record Request {part:u32,tip:Tip,local:r.Point,weight:f64,chain:Option<Chain>,}
pub fn link(parent:u32,pivot:r.Point)->Link {
    return Link{parent:parent,pivot:pivot,world:r.Transform{axes:r.identity(),offset:r.zero()}};
}
pub fn rigid(p:r.Point)->Tip {return Tip{point:p,jacobian:r.identity()};}
pub fn mapped(p:r.Point,map:fn(r.Point)->r.Point)->Tip {
    let e=0.001f64;
    let x=r.point(e,0f64,0f64);
    let y=r.point(0f64,e,0f64);
    let z=r.point(0f64,0f64,e);
    let j=deform.jacobian(map(r.add(p,x)),map(r.sub(p,x)),map(r.add(p,y)),map(r.sub(p,y)),map(r.add(p,z)),map(r.sub(p,z)),e);
    return Tip{point:map(p),jacobian:j};
}
fn part(rig:List<Link>,id:u32)->Link {return rig.at_or(id,link(length(rig),r.zero()));}
pub fn joint(rig:List<Link>,id:u32)->r.Point {
    let row=part(rig,id);
    return r.place(row.world,row.pivot);
}
pub fn position(rig:List<Link>,q:Request)->r.Point {return r.place(part(rig,q.part).world,q.tip.point);}
pub fn normalAt(rig:List<Link>,q:Request)->r.Point {
    return normal(product(part(rig,q.part).world.axes,q.tip.jacobian),q.local);
}
fn under(rig:List<Link>,id:u32,root:u32)->Bool {
    let n=length(rig);
    let stop=repeat_until(n,id,fn(i)=>i==root||i>=n,fn(j)=>fn(i)=>part(rig,i).parent);
    return stop==root;
}
fn shift(l:Link,t:r.Transform)->Link {
    return Link{..l,world:r.Transform{axes:product(t.axes,l.world.axes),offset:r.place(t,l.world.offset)}};
}
fn move(rig:List<Link>,id:u32,t:r.Transform)->List<Link> {
    return rig.map_indexed(fn(i)=>fn(l)=>if under(rig,i,id) {shift(l,t)} else {l});
}
fn rotate(rig:List<Link>,id:u32,turn:r.Matrix)->List<Link> {
    let p=joint(rig,id);
    return move(rig,id,r.pivot(turn,p,p));
}
fn reach(rig:List<Link>,q:Request,c:Chain,goal:r.Point)->List<Link> {
    let pole=c.pole.fold(fn(p)=>p,fn(unit)=>r.zero());
    let plan=puppet.reach(joint(rig,c.upper),joint(rig,c.lower),position(rig,q),goal,1f64,pole,c.pole!=None);
    let next=if plan.upper.active {rotate(rig,c.upper,plan.upper.matrix)} else {rig};
    let lower=puppet.lower(joint(next,c.lower),position(next,q),plan.tip);
    return if lower.active {rotate(next,c.lower,lower.matrix)} else {next};
}
fn articulated(rig:List<Link>,q:Request,c:Chain,goal:r.Point,n:r.Point,strength:f64,turn:r.Matrix)->List<Link> {
    if q.part==c.lower {
        let solved=reach(rig,q,c,goal);
        let adjust=twist(position(solved,q),joint(solved,q.part),normalAt(solved,q),n,strength,q.weight);
        return if adjust.active {rotate(solved,q.part,adjust.rotation)} else {solved};
    }
    let end=part(rig,q.part);
    let desired=anchors.basis(product(turn,end.world.axes));
    let target=wrist(goal,turn,position(rig,q),joint(rig,q.part));
    let moved=reach(rig,Request{..q,tip:rigid(end.pivot)},c,target);
    let current=anchors.basis(part(moved,q.part).world.axes);
    return rotate(moved,q.part,relative(desired,current));
}
fn pin(rig:List<Link>,q:Request,goal:r.Point,turn:r.Matrix)->List<Link> {
    let turned=rotate(rig,q.part,turn);
    return move(turned,q.part,r.Transform{axes:r.identity(),offset:r.sub(goal,position(turned,q))});
}
pub fn seat(rig:List<Link>,q:Request,goal:r.Point,n:r.Point,strength:f64)->List<Link> {
    let turn=tilt(normalAt(rig,q),n,strength,q.weight);
    return q.chain.fold(fn(c)=>articulated(rig,q,c,goal,n,strength,turn),fn(unit)=>pin(rig,q,goal,turn));
}

record Helper {part:u32,limit:f64,weight:f64,}
record Turn {part:u32,degrees:f64,}
record Assistance {rig:List<Link>,spent:List<f64>,turns:List<Turn>,}
fn spend(a:Assistance,h:Helper,upper:u32,target:r.Point,force:f64)->Assistance {
    let delta=support(joint(a.rig,h.part),joint(a.rig,upper),target,h.limit,h.weight,force,a.spent.at_or(h.part,0f64));
    if !delta.active {return a;}
    let turns=a.turns.concat([Turn{part:h.part,degrees:delta.degrees}]);
    let spent=buffer(a.spent).set(h.part,delta.spent).freeze();
    return Assistance{rig:rotate(a.rig,h.part,delta.rotation),spent:spent,turns:turns};
}
pub fn assist(rig:List<Link>,q:Request,helpers:List<Helper>,target:r.Point,weight:f64,budget:List<f64>,locked:fn(u32)->Bool)->Assistance {
    let spent=rig.map_indexed(fn(i)=>fn(l)=>budget.at_or(i,0f64));
    var state:Assistance=Assistance{rig:rig,spent:spent,turns:[]};
    if length(helpers)==0||q.chain==None {return state;}
    let c=q.chain.fold(fn(v)=>v,fn(unit)=>Chain{upper:0,lower:0,pole:None});
    let force=pressure(joint(rig,c.upper),joint(rig,c.lower),position(rig,q),target,weight);
    for h in helpers {
        if force>0f64&&h.part<length(rig)&&!locked(h.part) {state=spend(state,h,c.upper,target,force);}
    }
    return state;
}
