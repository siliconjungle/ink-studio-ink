module StudioPhysicsJoints;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "portworld_core.ink" as core;
import "physics_groups.ink" as group;

// Mounted assemblies in pu4-world-mechanics.js have two independent
// dependency orders. A transmission need not follow the parent hierarchy.
record Mount {
    id:String,kind:String,child:String,parent:String,axis:r.Point,offset:r.Point,anchor:r.Point,
    low:f64,high:f64,at:f64,speed:f64,position:Bool,drive:String,ratio:f64,capacity:f64,load:f64,
    power:Bool,idle:f64,gravityLoad:Bool,externalLoad:Bool,
}
pub fn mount(id:String,kind:String,child:String,parent:String,offset:r.Point)->Mount {
    return Mount{id:id,kind:kind,child:child,parent:parent,axis:r.point(0f64,1f64,0f64),offset:offset,anchor:r.zero(),
        low:-1e6f64,high:1e6f64,at:0f64,speed:0f64,position:false,drive:"",ratio:1f64,capacity:1e9f64,load:0f64,
        power:false,idle:1f64,gravityLoad:false,externalLoad:false};
}
fn empty()->Mount {return mount("","fixed","","",r.zero());}
record Joint {
    id:String,active:Bool,value:f64,speed:f64,load:f64,stalled:Bool,networkLoad:f64,
    demand:f64,grant:f64,draw:f64,limited:Bool,gravity:f64,
}
record Plan {spec:List<Mount>,owners:List<u32>,drives:List<u32>,}
record Signal {joint:String,drive:Bool,value:f64,load:f64,power:f64,}
pub fn signal(id:String)->Signal {return Signal{joint:id,drive:false,value:0f64,load:0f64,power:0f64};}
fn initialJoint(spec:Mount)->Joint {
    return Joint{id:spec.id,active:true,value:g.clamp(spec.at,spec.low,spec.high),speed:0f64,load:0f64,
        stalled:false,networkLoad:0f64,demand:0f64,grant:0f64,draw:0f64,limited:false,gravity:0f64};
}
pub fn missing()->Joint {return Joint{..initialJoint(empty()),active:false};}
pub fn initial(plan:Plan)->List<Joint> {return plan.spec.map(fn(s)=>initialJoint(s));}
fn finds(spec:List<Mount>,key:String,owner:Bool)->u32 {
    let stop=length(spec);
    if key=="" {return stop;}
    return repeat_until(stop,0,fn(i)=>if owner {spec.at_or(i,empty()).child==key} else {spec.at_or(i,empty()).id==key},
        fn(k)=>fn(i)=>i+1);
}
fn validControl(j:Mount)->Bool {
    let kind=j.kind;
    if kind!="fixed" && kind!="shaft" && kind!="hinge" && kind!="slider" {return false;}
    if j.power && (j.idle<=0f64 || !is_finite(j.idle) || j.drive!="" || kind=="fixed") {return false;}
    if j.gravityLoad && (!j.power || kind!="slider") {return false;}
    return is_finite(j.low) && is_finite(j.high) && j.low<=j.high && is_finite(j.at) && is_finite(j.speed) &&
        is_finite(j.capacity) && j.capacity>=0f64 && is_finite(j.load) && j.load>=0f64 && is_finite(j.ratio) && j.ratio!=0f64;
}
fn valid(spec:List<Mount>,bodies:List<group.Body>,j:Mount,i:u32)->Bool {
    if !core.identifier(j.id) || j.child==j.parent || group.find(bodies,j.child).id=="" {return false;}
    if j.parent!="" && group.find(bodies,j.parent).id=="" {return false;}
    if j.drive!="" && finds(spec,j.drive,false)>=length(spec) {return false;}
    return finds(spec,j.id,false)==i && finds(spec,j.child,true)==i && group.finite(j.axis) &&
        g.len(j.axis)>1e-8f64 && group.finite(j.anchor) && group.finite(j.offset) && validControl(j);
}
fn has(rows:List<u32>,k:u32)->Bool {return foldl(rows,false,fn(i)=>fn(ok)=>ok || i==k);}
record Chain {next:u32,stack:List<u32>,}
fn order(spec:List<Mount>,owner:Bool)->List<u32> {
    let n=length(spec);
    let keys=core.agent_order([spec.map(fn(j)=>j.id)]);
    let parent=spec.map(fn(j)=>finds(spec,if owner {j.parent} else {j.drive},owner));
    var rows:List<u32>=[];
    var valid:Bool=true;
    for key in keys {
        let start=Chain{next:key.i,stack:[]};
        let done=rows;
        let chain=repeat_until(n,start,fn(q)=>q.next>=n || has(done,q.next),
            fn(i)=>fn(q)=>Chain{next:parent.at_or(q.next,n),stack:[q.next].concat(q.stack)});
        if chain.next<n && !has(done,chain.next) {valid=false;}
        if valid {rows=rows.concat(chain.stack);}
    }
    return if valid {rows} else {[]};
}
pub fn compile(spec:List<Mount>,bodies:List<group.Body>)->Result<Plan,String> {
    let n=length(spec);
    if n>512 {return Err("Joint budget exceeded");}
    let ok=repeat_until(n,true,fn(v)=>!v,fn(i)=>fn(v)=>valid(spec,bodies,spec.at_or(i,empty()),i));
    if !ok {return Err("Invalid joint settings or duplicate mount");}
    let owners=order(spec,true);
    let drives=order(spec,false);
    if length(owners)!=n || length(drives)!=n {return Err("Mechanical connection cycle");}
    return Ok(Plan{spec:spec,owners:owners,drives:drives});
}
pub fn detach(plan:Plan,state:List<Joint>,id:String)->Result<List<Joint>,String> {
    let i=finds(plan.spec,id,false);
    let q=state.at_or(i,missing());
    if !q.active {return Err("Unknown or detached joint");}
    return Ok(buffer(state).set(i,Joint{..q,active:false,speed:0f64}).freeze());
}
fn driven(spec:Mount,j:Joint,control:Signal,dt:f64)->f64 {
    let fallback=if spec.position {spec.at} else {spec.speed};
    let input=if control.drive {control.value} else {fallback};
    if !spec.position {return input;}
    return g.clamp((input-j.value)/dt,-g.abs(spec.speed),g.abs(spec.speed));
}
fn axis(spec:Mount)->r.Point {return g.norm(spec.axis,r.point(0f64,1f64,0f64));}
record Train {root:u32,ratio:f64,load:f64,driver:u32,}
fn vacant()->Train {return Train{root:0,ratio:1f64,load:0f64,driver:0};}
fn trains(plan:Plan,joints:List<Joint>,controls:List<Signal>)->List<Train> {
    let n=length(joints);
    var rows:Buffer<Train>=buffer_fill(n,vacant());
    for i in plan.drives {
        let spec=plan.spec.at_or(i,empty());
        let j=joints.at_or(i,missing());
        let k=finds(plan.spec,spec.drive,false);
        let linked=j.active && joints.at_or(k,missing()).active;
        let up=rows.at_or(k,vacant());
        let root=if linked {up.root} else {i};
        let ratio=if linked {up.ratio*spec.ratio} else {1f64};
        let load=if spec.externalLoad {spec.load+r.max(0f64,controls.at_or(i,signal("")).load)} else {spec.load};
        rows=rows.set(i,Train{root:root,ratio:ratio,load:load,driver:k});
    }
    return rows.freeze();
}
fn efforts(plan:Plan,joints:List<Joint>,transmission:List<Train>)->List<f64> {
    var loads:Buffer<f64>=buffer_fill(length(joints),0f64);
    for i in plan.drives {
        let t=transmission.at_or(i,vacant());
        if joints.at_or(i,missing()).active {
            let prev=loads.at_or(t.root,0f64);
            loads=loads.set(t.root,prev+t.load*g.abs(t.ratio));
        }
    }
    return loads.freeze();
}
fn lift(plan:Plan,rows:List<Joint>,bodies:List<group.Body>)->List<f64> {
    var masses:Buffer<f64>=buffer(bodies.map(fn(b)=>b.mass));
    let order=plan.owners;
    var j:u32=length(order);
    for item in order {
        j=j-1;
        let i=order.at_or(j,0);
        let spec=plan.spec.at_or(i,empty());
        if spec.parent!="" && rows.at_or(i,missing()).active {
            let parent=group.index(bodies,spec.parent);
            let child=group.index(bodies,spec.child);
            let sum=masses.at_or(parent,0f64)+masses.at_or(child,0f64);
            masses=masses.set(parent,sum);
        }
    }
    return masses.freeze();
}
record Frame {
    plan:Plan,joints:List<Joint>,bodies:List<group.Body>,controls:List<Signal>,trains:List<Train>,
    effort:List<f64>,gravity:List<r.Point>,masses:List<f64>,dt:f64,
}
fn load(frame:Frame,spec:Mount,requested:f64)->f64 {
    if requested==0f64 || !spec.gravityLoad {return 0f64;}
    let parent=group.find(frame.bodies,spec.parent);
    let child=group.index(frame.bodies,spec.child);
    let world=r.apply(parent.rotation,axis(spec));
    let sign=if requested<0f64 {-1f64} else {1f64};
    return r.max(0f64,-sign*r.dot(frame.gravity.at_or(child,r.zero()),world))*frame.masses.at_or(child,0f64);
}
fn motor(spec:Mount,input:f64,effort:f64,grant:f64)->f64 {
    if !spec.power {return input;}
    if grant<spec.idle {return 0f64;}
    if effort<=0f64 {return input;}
    let max=(grant-spec.idle)/effort;
    return g.clamp(input,-max,max);
}
fn power(q:Joint,spec:Mount,requested:f64,grant:f64)->Joint {
    if !spec.power {return q;}
    let demand=if q.active && !q.stalled && requested!=0f64 {g.abs(requested)*q.networkLoad+spec.idle} else {0f64};
    let draw=if q.speed!=0f64 {r.min(grant,g.abs(q.speed)*q.networkLoad+spec.idle)} else {0f64};
    return Joint{..q,demand:demand,draw:draw,grant:grant,limited:demand-grant>1e-9f64*r.max(1f64,demand)};
}
fn turn(frame:Frame,i:u32,parent:Joint,owner:Joint)->Joint {
    let s=frame.plan.spec.at_or(i,empty());
    let q=frame.joints.at_or(i,missing());
    let train=frame.trains.at_or(i,vacant());
    let driver=frame.plan.spec.at_or(train.root,empty());
    let control=frame.controls.at_or(i,signal(""));
    let dt=frame.dt;
    let raw=driven(s,q,control,dt);
    let requested=if s.power && q.active {(g.clamp(q.value+raw*dt,s.low,s.high)-q.value)/dt} else {raw};
    let extra=if q.active {load(frame,s,requested)} else {0f64};
    let rootLoad=if i==train.root {frame.effort.at_or(i,0f64)+extra} else {owner.networkLoad};
    let stalled=q.active && rootLoad>driver.capacity;
    let grant=r.max(control.power,0f64);
    let rate=if train.root==i {motor(s,requested,rootLoad,grant)} else {parent.speed*s.ratio};
    let velocity=if q.active && !stalled && s.kind!="fixed" {rate} else {0f64};
    let value=g.clamp(q.value+velocity*dt,s.low,s.high);
    let next=Joint{..q,value:value,speed:(value-q.value)/dt,load:train.load,networkLoad:rootLoad,stalled:stalled,gravity:extra};
    return power(next,s,requested,grant);
}
pub fn advance(plan:Plan,rows:List<Joint>,bodies:List<group.Body>,signals:List<Signal>,gravity:r.Point,dt:f64)->Result<List<Joint>,String> {
    return advanceLocal(plan,rows,bodies,signals,bodies.map(fn(b)=>gravity),dt);
}
pub fn advanceLocal(plan:Plan,rows:List<Joint>,bodies:List<group.Body>,signals:List<Signal>,gravity:List<r.Point>,dt:f64)->Result<List<Joint>,String> {
    if length(rows)==0 {return Ok(rows);}
    let controls=plan.spec.map(fn(j)=>foldl(signals,signal(j.id),fn(v)=>fn(prev)=>if v.joint==j.id {v} else {prev}));
    let chains=trains(plan,rows,controls);
    let ok=foldl(chains,true,fn(t)=>fn(valid)=>valid && is_finite(t.ratio) && g.abs(t.ratio)<=1e6f64);
    if !ok {return Err("Transmission ratio exceeds its budget");}
    let frame=Frame{plan:plan,joints:rows,bodies:bodies,controls:controls,trains:chains,effort:efforts(plan,rows,chains),
        gravity:gravity,masses:lift(plan,rows,bodies),dt:dt};
    var result:Buffer<Joint>=buffer(rows);
    for i in plan.drives {
        let t=chains.at_or(i,vacant());
        let parent=result.at_or(t.driver,missing());
        let owner=result.at_or(t.root,missing());
        result=result.set(i,turn(frame,i,parent,owner));
    }
    return Ok(result.freeze());
}

fn mounted(spec:Mount,j:Joint,child:group.Body,parent:group.Body,rest:group.Body,previous:group.Body,dt:f64)->group.Body {
    let spin=spec.kind=="hinge" || spec.kind=="shaft";
    let v=axis(spec);
    let turn=if spin {g.rot(v,j.value)} else {r.identity()};
    let offset=r.apply(turn,spec.offset);
    let local=r.add(spec.anchor,if spec.kind=="slider" {g.mad(offset,v,j.value)} else {offset});
    let p=r.add(parent.position,r.apply(parent.rotation,local));
    let velocity=if dt>0f64 {r.scale(r.sub(p,previous.position),1f64/dt)} else {parent.velocity};
    let angular=g.mad(parent.angular,r.apply(parent.rotation,v),if spin {j.speed} else {0f64});
    let rotation=r.multiply(r.multiply(parent.rotation,turn),rest.rotation);
    return group.Body{..child,root:parent.root,position:p,rotation:rotation,velocity:velocity,angular:angular};
}
pub fn place(plan:Plan,joints:List<Joint>,bodies:List<group.Body>,rest:List<group.Body>,previous:List<group.Body>,dt:f64)->List<group.Body> {
    let roots=bodies.map(fn(b)=>group.Body{..b,root:b.id});
    var result:Buffer<group.Body>=buffer(roots);
    for i in plan.owners {
        let spec=plan.spec.at_or(i,empty());
        let j=joints.at_or(i,missing());
        if j.active {
            let k=group.index(roots,spec.child);
            let child=result.at_or(k,group.blank());
            let parent=result.at_or(group.index(roots,spec.parent),group.blank());
            let raw=group.find(rest,spec.child);
            let old=group.find(previous,spec.child);
            result=result.set(k,mounted(spec,j,child,parent,raw,old,dt));
        }
    }
    return result.freeze();
}
