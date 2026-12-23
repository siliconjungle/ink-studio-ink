module StudioAnimationViewPoses;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_deform.ink" as d;
import "animation_raised.ink" as raised;
import "js_math.ink" as math;
import "js_number.ink" as number;

fn epsilon()->f64 {return 1e-7f64;}
fn radians()->f64 {return r.pi()/180f64;}
record Bend {id:u32,angle:f64,}
record Edit {id:u32,move:r.Point,rotation:r.Point,}
record Sector {yaw:f64,width:f64,elbows:List<Bend>,props:List<Edit>,}
record Adjustment {used:Bool,move:r.Point,rotation:r.Point,}
record Camera {frame:r.Matrix,yaw:f64,hasYaw:Bool,direction:f64,}
record Blend {weights:List<f64>,elbows:List<f64>,props:List<Adjustment>,order:List<u32>,}
pub fn valid_prop(move:r.Point,rotation:r.Point)->Bool {
    return m.len(move)<=100f64&&math.abs(rotation.x)<=90f64&&math.abs(rotation.y)<=90f64&&math.abs(rotation.z)<=90f64;
}
pub fn camera(a:r.Matrix,anchor:r.Point,ray:r.Point,ortho:Bool)->Camera {
    let frame=m.polar(a);
    let local=r.apply(r.transpose(frame),if ortho {ray} else {r.sub(ray,anchor)});
    let norm=m.len(local);
    let planar=math.hypot(local.x,local.z);
    let yaw=if planar>epsilon() {math.atan2(local.x,local.z)/radians()} else {0f64};
    let direction=r.smooth(math.min(1f64,planar/math.max(epsilon(),norm*0.18f64)));
    return Camera{frame:frame,yaw:yaw,hasYaw:planar>epsilon(),direction:direction};
}
fn response(s:Sector,yaw:f64)->f64 {
    let distance=math.abs(raised.view_angle(yaw-raised.view_angle(s.yaw)));
    return r.smooth(math.max(0f64,1f64-distance/(s.width/2f64)));
}
fn weights(c:Camera,layers:List<Sector>)->List<f64> {
    let samples=layers.map(fn(s)=>response(s,c.yaw));
    var total:f64=0f64;
    for v in samples {total=total+v;}
    let gain=c.direction/math.max(1f64,total);
    return samples.map(fn(v)=>v*gain);
}
fn blank()->Adjustment {return Adjustment{used:false,move:r.zero(),rotation:r.zero()};}
pub fn blend(c:Camera,layers:List<Sector>,limbs:u32,count:u32)->Blend {
    let amounts=weights(c,layers);
    var elbows:Buffer<f64>=buffer_fill(limbs,0f64);
    var props:Buffer<Adjustment>=buffer_fill(count,blank());
    var order:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for layer in layers {
        let k=amounts.at_or(i,0f64);
        if number.truthy(k) {
            for bend in layer.elbows {
                let prior=elbows.at_or(bend.id,0f64);
                elbows=elbows.set(bend.id,prior+bend.angle*k);
            }
            for row in layer.props {
                let old=props.at_or(row.id,blank());
                if !old.used {order=order.push(row.id);}
                let updated=Adjustment{used:true,move:m.mad(old.move,row.move,k),rotation:m.mad(old.rotation,row.rotation,k)};
                props=props.set(row.id,updated);
            }
        }
        i=i+1;
    }
    return Blend{weights:amounts,elbows:elbows.freeze(),props:props.freeze(),order:order.freeze()};
}

record Limb {shoulder:r.Point,elbow:r.Point,hand:r.Point,contact:r.Point,rotation:r.Matrix,}
record Hold {pivot:r.Point,move:r.Point,rotation:r.Point,gain:f64,}
record Prop {pivot:r.Point,delta:r.Matrix,at:r.Point,changed:Bool,}
record Arm {active:Bool,target:r.Point,goal:r.Point,upper:r.Matrix,wrist:r.Matrix,}
record Contact {error:f64,valid:Bool,}
fn turn(from:r.Point,to:r.Point)->r.Matrix {
    let a=m.unit(from);
    let b=m.unit(to);
    let axis=r.cross(a,b);
    let s=m.len(axis);
    let c=r.dot(a,b);
    if s<epsilon() {
        return if c<0f64 {m.rot(m.perp(a),r.pi())} else {r.identity()};
    }
    return m.rot(r.scale(axis,1f64/s),math.atan2(s,c));
}
fn radial(point:r.Point,root:r.Point,axis:r.Point)->r.Point {
    let delta=r.sub(point,root);
    return m.norm(m.mad(delta,axis,-r.dot(delta,axis)),m.perp(axis));
}
// All hands attached to a rigid prop must agree on one amount of travel.
// Include angular travel in the bound before applying any tentative edits.
fn reserve(limb:Limb)->f64 {
    let a=m.dist(limb.shoulder,limb.elbow);
    let b=m.dist(limb.elbow,limb.hand);
    let dist=m.dist(limb.shoulder,limb.hand);
    return math.max(0f64,math.min(a+b-dist,dist-math.abs(a-b))-epsilon());
}
pub fn hold(frame:r.Matrix,pivot:r.Point,pose:Adjustment,limbs:List<Limb>,prior:f64)->Hold {
    let move=r.apply(frame,pose.move);
    let rot=pose.rotation;
    let angular=math.abs(rot.x)*radians()+math.abs(rot.y)*radians()+math.abs(rot.z)*radians();
    var gain:f64=prior;
    for limb in limbs {
        let bound=m.len(move)+angular*m.dist(limb.hand,pivot);
        if bound>epsilon() {gain=math.min(gain,reserve(limb)/bound);}
    }
    return Hold{pivot:pivot,move:move,rotation:rot,gain:gain};
}
pub fn prop(frame:r.Matrix,held:Hold,gain:f64)->Prop {
    let delta=r.multiply(frame,r.multiply(d.euler(r.scale(held.rotation,gain)),r.transpose(frame)));
    let at=m.mad(held.pivot,held.move,gain);
    let changed=gain>0f64&&(m.len(held.move)>epsilon()||m.len(held.rotation)>epsilon());
    return Prop{pivot:held.pivot,delta:delta,at:at,changed:changed};
}
pub fn still()->Prop {return Prop{pivot:r.zero(),delta:r.identity(),at:r.zero(),changed:false};}
fn rigid(p:Prop,q:r.Point)->r.Point {
    return if p.changed {r.add(p.at,r.apply(p.delta,r.sub(q,p.pivot)))} else {q};
}
fn elbow(l:Limb,dir:r.Point,dist:f64,a:f64,b:f64,bend:f64)->r.Matrix {
    let axis=r.scale(dir,1f64/dist);
    let old=m.norm(r.sub(l.hand,l.shoulder),axis);
    let along=(a*a-b*b+dist*dist)/(2f64*dist);
    let radius=sqrt(math.max(0f64,a*a-along*along));
    let pole=r.apply(turn(old,axis),radial(l.elbow,l.shoulder,old));
    let bendAxis=r.apply(m.rot(axis,bend*radians()),pole);
    let mid=m.mad(m.mad(l.shoulder,axis,along),bendAxis,radius);
    return turn(r.sub(l.elbow,l.shoulder),r.sub(mid,l.shoulder));
}
pub fn arm(l:Limb,p:Prop,bend:f64)->Arm {
    let target=rigid(p,l.hand);
    let goal=rigid(p,l.contact);
    let a=m.dist(l.shoulder,l.elbow);
    let b=m.dist(l.elbow,l.hand);
    let dir=r.sub(target,l.shoulder);
    let dist=m.len(dir);
    let active=(p.changed||math.abs(bend)>epsilon())&&math.min(a,b)>epsilon()&&dist>epsilon();
    let upper=if active {elbow(l,dir,dist,a,b,bend)} else {r.identity()};
    let wrist=if p.changed {r.multiply(p.delta,l.rotation)} else {l.rotation};
    return Arm{active:active,target:target,goal:goal,upper:upper,wrist:wrist};
}
pub fn lower(elbow:r.Point,hand:r.Point,target:r.Point)->r.Matrix {
    return turn(r.sub(hand,elbow),r.sub(target,elbow));
}
pub fn wrist(wanted:r.Matrix,current:r.Matrix)->r.Matrix {return r.multiply(wanted,m.inv(current));}
pub fn contact(goal:r.Point,actual:r.Point)->Contact {
    let err=m.dist(goal,actual);
    return Contact{error:err,valid:err<=2e-5f64};
}
