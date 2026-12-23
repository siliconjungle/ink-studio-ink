module StudioAnimationPuppet;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_deform.ink" as d;
import "animation_motion.ink" as motion;
import "js_math.ink" as math;
import "js_number.ink" as number;

// The pivot defaults to the splat centroid, but the bottom of the part
// follows its rest axis through that pivot, even for an off-centre hinge.
record Profile {lo:f64,hi:f64,center:r.Point,}
record Rest {base:r.Point,height:f64,}
pub fn blank()->Profile {return Profile{lo:1e9f64,hi:-1e9f64,center:r.zero()};}
pub fn profile(previous:Profile,positions:List<r.Point>,axis:r.Point,count:f64)->Profile {
    var state:Profile=previous;
    for p in positions {
        let h=r.dot(p,axis);
        let lo=if h<state.lo {h} else {state.lo};
        let hi=if h>state.hi {h} else {state.hi};
        let step=r.point(p.x/count,p.y/count,p.z/count);
        state=Profile{lo:lo,hi:hi,center:r.add(state.center,step)};
    }
    return state;
}
pub fn rest(s:Profile,pivot:r.Point,axis:r.Point)->Rest {
    return Rest{base:m.mad(pivot,axis,s.lo-r.dot(pivot,axis)),height:math.max(0.001f64,s.hi-s.lo)};
}

// Follow each parent chain to the first joint already placed. Unwind it
// in reverse so that siblings keep declaration order. Roots use id n.
record Chain {node:u32,ids:Buffer<u32>,}
record Order {used:Buffer<Bool>,ids:Buffer<u32>,cycle:Bool,}
fn place(parents:List<u32>,prior:Order,id:u32)->Order {
    if prior.cycle||prior.used.at_or(id,true) {return prior;}
    let n=length(parents);
    let start=Chain{node:id,ids:Buffer.empty()};
    let chain=repeat_until(n,start,fn(s)=>prior.used.at_or(s.node,true),
        fn(i)=>fn(s)=>Chain{node:parents.at_or(s.node,n),ids:s.ids.push(s.node)});
    if !prior.used.at_or(chain.node,true) {return Order{..prior,cycle:true};}
    let path=chain.ids.freeze();
    var i:u32=length(path);
    var used:Buffer<Bool>=prior.used;
    var ids:Buffer<u32>=prior.ids;
    for item in path {
        i=i-1;
        used=used.set(item,true);
        ids=ids.push(path.at_or(i,n));
    }
    return Order{used:used,ids:ids,cycle:false};
}
pub fn order(parents:List<u32>)->List<u32> {
    var state:Order=Order{used:buffer_fill(length(parents),false),ids:Buffer.empty(),cycle:false};
    var id:u32=0;
    for parent in parents {
        state=place(parents,state,id);
        id=id+1;
    }
    return state.ids.freeze();
}

record Channels {stretch:f64,waist:f64,bx:f64,bz:f64,inflate:f64,taper:f64,arc:f64,twist:f64,fold:f64,}
record Shapes {body:Bool,morph:Bool,fold:Bool,radians:f64,offset:f64,width:f64,}
pub fn channels(c:Channels,height:f64)->Shapes {
    let body=c.stretch!=1f64||number.truthy(c.waist)||number.truthy(c.bx)||number.truthy(c.bz);
    let morph=number.truthy(c.inflate)||number.truthy(c.taper)||number.truthy(c.arc)||number.truthy(c.twist);
    return Shapes{body:body,morph:morph,fold:number.truthy(c.fold),radians:c.twist*r.pi()/180f64,
        offset:height*0.5f64,width:height*0.25f64};
}
pub fn side(up:r.Point,hint:r.Point,explicit:Bool)->r.Point {return d.basis(up,hint,explicit).x;}
record Joint {
    pivot:r.Point,rot:r.Point,turn:r.Matrix,scale:r.Point,pos:r.Point,
    rotate:Bool,turned:Bool,scaled:Bool,moved:Bool,
}
record Local {rotation:r.Matrix,transform:r.Transform,}
pub fn ride(parent:r.Transform,pivot:r.Point,jacobian:r.Matrix,mapped:r.Point)->r.Transform {
    // Discard deformation stretch while carrying the child around the
    // mapped pivot. The parent's own affine scale remains in effect.
    let turn=m.polar(jacobian);
    let shift=r.sub(mapped,r.apply(turn,pivot));
    return r.Transform{axes:r.multiply(parent.axes,turn),offset:r.place(parent,shift)};
}
pub fn relative(p:Joint)->Local {
    let local=if p.rotate {d.euler(p.rot)} else {r.identity()};
    let rotation=if p.turned {r.multiply(p.turn,local)} else {local};
    let linear=if p.scaled {r.multiply(rotation,r.diagonal(p.scale.x,p.scale.y,p.scale.z))} else {rotation};
    let at=if p.moved {r.add(p.pivot,p.pos)} else {p.pivot};
    return Local{rotation:rotation,transform:r.pivot(linear,p.pivot,at)};
}
pub fn solve(parent:r.Transform,local:r.Transform)->r.Transform {
    return r.Transform{axes:r.multiply(parent.axes,local.axes),offset:r.place(parent,local.offset)};
}
pub fn world(frame:r.Transform,p:r.Point)->r.Point {return r.place(frame,p);}
pub fn turn(parent:r.Matrix,q:r.Matrix,prior:r.Matrix,hasPrior:Bool)->r.Matrix {
    let local=r.multiply(m.inv(parent),r.multiply(q,parent));
    return if hasPrior {r.multiply(local,prior)} else {local};
}
pub fn move(parent:r.Matrix,delta:r.Point,prior:r.Point,hasPrior:Bool)->r.Point {
    let local=r.apply(m.inv(parent),delta);
    return if hasPrior {r.add(prior,local)} else {local};
}
record Turn {active:Bool,matrix:r.Matrix,}
fn limited(cur:r.Point,want:r.Point,limit:f64,w:f64)->Turn {
    let axis=r.cross(cur,want);
    let sine=m.len(axis);
    if sine<1e-7f64 {return Turn{active:false,matrix:r.identity()};}
    let angle=math.atan2(sine,r.dot(cur,want));
    return Turn{active:true,matrix:m.rot(r.scale(axis,1f64/sine),math.min(angle,limit)*w)};
}
fn forward(a:r.Matrix,axis:r.Point)->r.Point {return m.unit(r.apply(a,m.unit(axis)));}
pub fn look(a:r.Matrix,axis:r.Point,at:r.Point,target:r.Point,limit:f64,w:f64)->Turn {
    return limited(forward(a,axis),m.unit(r.sub(target,at)),limit*r.pi()/180f64,w);
}
pub fn pin(at:r.Point,target:r.Point,w:f64)->r.Point {return r.scale(r.sub(target,at),w);}
record Reach {goal:r.Point,tip:r.Point,upper:Turn,}
pub fn reach(a:r.Point,b:r.Point,e:r.Point,target:r.Point,w:f64,pole:r.Point,explicit:Bool)->Reach {
    let goal=m.lerp(e,target,w);
    let direction=if explicit {pole} else {r.sub(b,m.lerp(a,e,0.5f64))};
    let ik=motion.ik2(a,goal,m.dist(a,b),m.dist(b,e),direction);
    let upper=limited(m.unit(r.sub(b,a)),m.unit(r.sub(ik.mid,a)),r.pi(),1f64);
    return Reach{goal:goal,tip:ik.tip,upper:upper};
}
pub fn lower(b:r.Point,e:r.Point,tip:r.Point)->Turn {
    return limited(m.unit(r.sub(e,b)),m.unit(r.sub(tip,b)),r.pi(),1f64);
}
record Move {active:Bool,delta:r.Point,}
pub fn distance(at:r.Point,target:r.Point,dist:f64,mode:String,w:f64)->Move {
    let dl=r.sub(at,target);
    let size=m.len(dl);
    if (mode=="closer"&&size<=dist)||(mode=="further"&&size>=dist) {return Move{active:false,delta:r.zero()};}
    let direction=if size>1e-9f64 {r.scale(dl,1f64/size)} else {r.point(1f64,0f64,0f64)};
    return Move{active:true,delta:pin(at,m.mad(target,direction,dist),w)};
}
pub fn path(at:r.Point,target:r.Point,offset:r.Point,explicit:Bool,w:f64)->r.Point {
    return pin(at,if explicit {r.add(target,offset)} else {target},w);
}
pub fn orient(a:r.Matrix,axis:r.Point,tangent:r.Point,w:f64)->Turn {
    return limited(forward(a,axis),m.unit(tangent),r.pi(),w);
}
pub fn hidden()->r.Transform {
    return r.Transform{axes:r.diagonal(1e-4f64,1e-4f64,1e-4f64),offset:r.point(0f64,-99f64,0f64)};
}
