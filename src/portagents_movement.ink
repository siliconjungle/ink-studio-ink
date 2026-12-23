module StudioMovement;
import "portagents_contract.ink" as c;
import "rig.ink" as r;
import "geometry_math.ink" as v;
import "js_math.ink" as m;
import "portagents_vehicle.ink" as vehicle;

record Field {key:String,source:String,value:f64,}
fn setting(key:String,value:f64)->Field {return Field{key:key,source:"",value:value};}
fn tuned(key:String,source:String)->Field {return Field{key:key,source:source,value:0f64};}
pub fn profile(name:String,kind:String)->List<Field> {
    if name=="auto"||!c.identifier(name,false) {return [];}
    if kind=="walk" {return [tuned("speed","walkSpeed"),tuned("acceleration","groundAcceleration"),
        tuned("airAcceleration","airAcceleration"),tuned("jumpSpeed","jumpSpeed")];}
    if kind=="swim" {return [tuned("speed","swimSpeed"),tuned("verticalSpeed","swimVerticalSpeed"),
        tuned("acceleration","swimAcceleration"),tuned("currentScale","currentScale"),tuned("buoyancy","buoyancy")];}
    if kind=="climb" {return [setting("speed",1.3f64),setting("verticalSpeed",2.3f64),setting("acceleration",20f64)];}
    if kind=="fly" {return [setting("speed",5f64),setting("verticalSpeed",3f64),setting("acceleration",16f64)];}
    if kind=="vehicle" {return [setting("speed",9f64),setting("reverseSpeed",3f64),setting("acceleration",7f64),
        setting("braking",12f64),setting("turnRate",2.4f64)];}
    return [];
}
pub fn valid(key:String,value:f64)->Bool {
    if key=="buoyancy" {return m.abs(value)<=128f64;}
    return value>=0f64&&value<=if key=="turnRate" {32f64} else {128f64};
}
fn flat(p:r.Point)->r.Point {return r.point(p.x,0f64,p.z);}
pub fn nonzero(p:r.Point)->Bool {return v.len(p)>0.00000001f64;}
pub fn normal(p:r.Point)->r.Point {return v.norm(p,r.point(0f64,1f64,0f64));}
pub fn free(move:r.Point,face:r.Point,speed:f64,verticalSpeed:f64,jump:Bool,vertical:f64)->r.Point {
    let axis=flat(face);
    let unit=normal(axis);
    let direction=if nonzero(axis) {v.mad(move,unit,-v.dot(move,unit))} else {move};
    return r.point(direction.x*speed,(if jump {1f64} else {vertical})*verticalSpeed,direction.z*speed);
}
record Vehicle {forward:r.Point,velocity:r.Point,}
pub fn drive(forward:r.Point,velocity:r.Point,throttle:f64,steer:f64,driver:vehicle.Shape_dynamics_0,traction:f64,dt:f64)->Vehicle {
    let f=v.norm(flat(forward),r.point(0f64,0f64,-1f64));
    let d=vehicle.dynamics(v.dot(velocity,f),throttle,steer,driver,traction,dt);
    let facing=r.point(f.x*d.cos-f.z*d.sin,0f64,f.x*d.sin+f.z*d.cos);
    return Vehicle{forward:facing,velocity:v.mul(facing,d.next)};
}

record Region {min:r.Point,max:r.Point,}
fn between(x:f64,a:f64,b:f64)->Bool {return x>=a&&x<=b;}
pub fn zone(p:r.Point,b:Region)->Bool {
    return between(p.x,b.min.x,b.max.x)&&between(p.y,b.min.y,b.max.y)&&between(p.z,b.min.z,b.max.z);
}
pub fn level(low:f64,high:f64)->f64 {return (low+high)*0.5f64;}
pub fn elevated(y:f64,radius:f64)->f64 {return y+m.max(0.15f64,radius);}
pub fn deep(surface:f64,y:f64,maxWade:f64)->Bool {return surface-y>maxWade;}
pub fn cost(weight:f64,wear:f64)->f64 {return weight*(1f64-m.min(1f64,m.max(0f64,wear)));}
pub fn same(a:r.Point,b:r.Point)->Bool {return m.hypot(a.x-b.x,a.z-b.z)<0.00000001f64;}
pub fn swimming(depth:f64,radius:f64)->Bool {return depth>0f64&&depth>=radius*0.6f64;}
pub fn surface(height:f64,radius:f64)->f64 {return height-radius*0.35f64;}
pub fn clearance(p:r.Point,radius:f64)->r.Point {return v.add(p,r.point(0f64,radius,0f64));}
fn indices(n:u32)->List<u32> {return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(unused)=>i);}
pub fn samples(a:r.Point,b:r.Point,radius:f64,ground:Bool)->List<r.Point> {
    let ratio:f64=v.dist(a,b)/m.max(0.08f64,radius*0.7f64);
    let minus:f64=0f64-ratio;
    let rounded:f64=floor(minus);
    let steps:f64=if ground {48f64} else {m.max(1f64,0f64-rounded)};
    if steps>4096f64 {return [];}
    let size:u32=u32_from_f64(steps).fold(fn(n)=>n,fn(u)=>0);
    let offset:u32=if ground {0} else {1};
    var result:Buffer<r.Point>=Buffer.empty();
    for i in indices(size+1-offset) {
        let t:f64=f64_from_u32(i+offset)/steps;
        result=result.push(v.lerp(a,b,t));
    }
    return result.freeze();
}
fn clamp(p:r.Point,b:Region)->r.Point {
    return r.point(v.clamp(p.x,b.min.x,b.max.x),v.clamp(p.y,b.min.y,b.max.y),v.clamp(p.z,b.min.z,b.max.z));
}
pub fn extras(a:r.Point,b:r.Point,radius:f64,region:Region)->List<r.Point> {
    let mid=v.lerp(a,b,0.5f64);
    let distance=m.max(radius*5f64,0.35f64);
    let directions=[r.point(1f64,0f64,0f64),r.point(-1f64,0f64,0f64),r.point(0f64,0f64,1f64),
        r.point(0f64,0f64,-1f64),r.point(0f64,1f64,0f64),r.point(0f64,-1f64,0f64)];
    var points:Buffer<r.Point>=Buffer.empty();
    for scale in [1f64,2f64,4f64] {
        for direction in directions {points=points.push(clamp(v.mad(mid,direction,distance*scale),region));}
    }
    return points.freeze();
}

// Dijkstra frontier. The host evaluates candidate arcs in the original
// order because probes may have observable side effects.
record Step {cost:f64,previous:u32,closed:Bool,}
record Arc {index:u32,cost:f64,}
record Frontier {node:u32,arcs:List<Arc>,done:Bool,route:List<u32>,distance:f64,}
fn empty(n:u32)->Step {return Step{cost:f64_from_bits(9218868437227405312),previous:n,closed:false};}
pub fn begin(n:u32)->List<Step> {
    return buffer_fill(n,empty(n)).set(0,Step{cost:0f64,previous:n,closed:false}).freeze();
}
fn route(steps:List<Step>)->List<u32> {
    let n=length(steps);
    var node:u32=1;
    var path:List<u32>=[];
    for i in indices(n) {
        if node<n {
            path=[node].concat(path);
            node=steps.at_or(node,empty(n)).previous;
        }
    }
    return path;
}
pub fn frontier(points:List<r.Point>,steps:List<Step>)->Frontier {
    let n=length(points);
    var best:f64=empty(n).cost;
    var node:u32=n;
    for i in indices(n) {
        let step=steps.at_or(i,empty(n));
        if !step.closed&&step.cost<best {node=i;best=step.cost;}
    }
    if node==n||node==1 {
        return Frontier{node:node,arcs:[],done:true,route:if node==1 {route(steps)} else {[]},distance:best};
    }
    var arcs:Buffer<Arc>=Buffer.empty();
    let origin=points.at_or(node,r.zero());
    for i in indices(n) {
        let step=steps.at_or(i,empty(n));
        if i!=node&&!step.closed {
            let next=best+v.dist(origin,points.at_or(i,r.zero()));
            if next<step.cost {arcs=arcs.push(Arc{index:i,cost:next});}
        }
    }
    return Frontier{node:node,arcs:arcs.freeze(),done:false,route:[],distance:best};
}
pub fn advance(steps:List<Step>,node:u32,accepted:List<Arc>)->List<Step> {
    var next:Buffer<Step>=Buffer.empty();
    var i:u32=0;
    for step in steps {
        next=next.push(Step{cost:step.cost,previous:step.previous,closed:step.closed||i==node});
        i=i+1;
    }
    for arc in accepted {next=next.set(arc.index,Step{cost:arc.cost,previous:node,closed:false});}
    return next.freeze();
}
