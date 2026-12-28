module StudioPhysicsMechanics;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "js_math.ink" as math;
import "portworld_core.ink" as core;
import "physics_contacts.ink" as c;
import "physics_colliders.ink" as hull;
import "physics_groups.ink" as group;
import "physics_joints.ink" as gear;
import "physics_boxpaint.ink" as boxpaint;
import "physics_stamps.ink" as coat;
import "physics_world.ink" as cloth;

// pu4-world-mechanics.js. The rig owns its named local colliders. Sheet
// geometry is borrowed from the previous committed world during a step.
record Force {
    id:String,kind:String,body:String,at:r.Point,axis:r.Point,magnitude:f64,input:f64,
    radius:f64,displacement:f64,density:f64,
}
pub fn force(id:String,kind:String,body:String)->Force {
    return Force{id:id,kind:kind,body:body,at:r.zero(),axis:r.point(0f64,1f64,0f64),magnitude:1f64,
        input:if kind=="sail" {1f64} else {0f64},radius:0.3f64,displacement:0f64,density:-1f64};
}
record Alignment {body:String,rate:f64,}
record Config {
    gravityField:Option<c.Field>,align:List<Alignment>,
    system:String,bodies:List<group.Body>,joints:List<gear.Mount>,forces:List<Force>,ground:f64,gravity:r.Point,
    drag:f64,friction:f64,mode:String,iterations:u32,impacts:Bool,measure:Bool,contacts:Bool,deformables:List<String>,
    channels:List<coat.Channel>,paints:List<boxpaint.Edit>,
}
pub fn settings(bodies:List<group.Body>)->Config {
    return Config{gravityField:None,align:[],system:"rig",bodies:bodies,joints:[],forces:[],ground:0f64,gravity:r.point(0f64,-9.81f64,0f64),
        drag:0.08f64,friction:-1f64,mode:"auto",iterations:10,impacts:false,measure:false,contacts:false,deformables:[],
        channels:[],paints:[]};
}
record Rig {config:Config,plan:gear.Plan,defs:List<coat.Channel>,atlas:List<boxpaint.Face>,advanced:Bool,continuous:Bool,}
record Event {kind:String,body:String,joint:String,chart:String,channel:String,face:String,}
fn event(kind:String,body:String)->Event {return Event{kind:kind,body:body,joint:"",chart:"",channel:"",face:""};}
record Track {entity:String,point:r.Point,support:String,material:String,weight:f64,wheel:String,}
record State {
    bodies:List<group.Body>,joints:List<gear.Joint>,impacts:List<group.Impact>,limited:Bool,
    loads:List<cloth.Reaction>,tracks:List<Track>,events:List<Event>,queued:List<Event>,atlas:List<boxpaint.Face>,
}
pub fn empty()->State {
    return State{bodies:[],joints:[],impacts:[],limited:false,loads:[],tracks:[],events:[],queued:[],atlas:[]};
}
record Routed {entity:String,point:r.Point,force:r.Point,}
record Reading {surface:Option<f64>,id:String,override:Bool,input:f64,sampled:Bool,wind:r.Point,depth:f64,density:f64,}
pub fn reading(id:String)->Reading {
    return Reading{surface:None,id:id,override:false,input:0f64,sampled:false,wind:r.zero(),depth:0f64,density:1f64};
}
// A numeric depth or depthAtPoint takes precedence over a sampled water
// level. Resolve the latter only once the joint and bent mount are posed.
pub fn water(id:String,depthAtPoint:Option<f64>,surface:Option<f64>,density:Option<f64>)->Reading {
    let level:Option<f64>=if depthAtPoint==None {surface} else {None};
    let depth=depthAtPoint.fold(fn(d)=>d,fn(u)=>0f64);
    let valid=level.fold(fn(y)=>is_finite(y),fn(u)=>depthAtPoint!=None && is_finite(depth));
    let rho=density.fold(fn(d)=>d,fn(u)=>1f64);
    return Reading{..reading(id),sampled:valid,depth:if valid {depth} else {0f64},surface:level,density:rho};
}
record Input {drives:List<gear.Signal>,forces:List<Reading>,fields:List<group.Sheet>,routed:List<Routed>,}
pub fn idle()->Input {return Input{drives:[],forces:[],fields:[],routed:[]};}
fn validMode(q:Config)->Bool {
    if q.mode!="auto" && q.mode!="continuous" && q.mode!="discrete" {return false;}
    return q.iterations>=1 && q.iterations<=32 && (q.mode!="discrete" || (!q.measure && !q.impacts));
}
fn has(keys:List<String>,id:String)->Bool {return foldl(keys,false,fn(k)=>fn(ok)=>ok || k==id);}
fn validNames(names:List<String>)->Bool {
    var prev:List<String>=[];
    var valid:Bool=true;
    for id in names {
        if !core.identifier(id) || has(prev,id) {valid=false;}
        prev=prev.concat([id]);
    }
    return valid;
}
fn validForce(f:Force)->Bool {
    return (f.kind=="thrust" || f.kind=="sail" || f.kind=="wheel" || f.kind=="buoyancy") &&
        group.finite(f.at) && group.finite(f.axis) && g.len(f.axis)>1e-8f64 && is_finite(f.input) &&
        is_finite(f.radius) && f.radius>0f64 && f.magnitude>=0f64 && is_finite(f.magnitude) &&
        f.displacement>=0f64 && is_finite(f.displacement) && (f.density== -1f64 || (is_finite(f.density) && f.density>=0f64));
}
fn validBody(b:group.Body)->Bool {
    if !group.valid(b) || (b.friction<0f64 && b.friction!= -1f64) || !is_finite(b.friction) {return false;}
    if !b.simple {return true;}
    let half=hull.half(b.parts);
    return length(b.parts)==1 && half.x>=0.01f64 && half.y>=0.01f64 && half.z>=0.01f64 &&
        b.parts.at_or(0,hull.empty())==hull.box(half);
}
fn local(q:Config)->Bool {return q.gravityField.fold(fn(f)=>true,fn(u)=>false);}
fn validAlignment(q:Config)->Bool {
    if !q.gravityField.fold(fn(f)=>c.validField(f),fn(u)=>true) {return false;}
    if !local(q) && length(q.align)>0 {return false;}
    if !validNames(q.align.map(fn(a)=>a.body)) {return false;}
    return foldl(q.align,true,fn(a)=>fn(ok)=>ok && group.find(q.bodies,a.body).id!="" && a.rate>=0f64 && a.rate<=1000f64);
}
fn valid(q:Config)->Bool {
    if !core.identifier(q.system) || !validMode(q) || !is_finite(q.ground) || !group.finite(q.gravity) {return false;}
    if !is_finite(q.drag) || q.drag<0f64 || !is_finite(q.friction) || (q.friction!= -1f64 && q.friction<0f64) {return false;}
    if length(q.deformables)>16 || !validNames(q.deformables) || length(q.bodies)>512 || length(q.forces)>512 {return false;}
    if !validNames(q.bodies.map(fn(b)=>b.id)) || !validNames(q.forces.map(fn(f)=>f.id)) {return false;}
    if !validAlignment(q) {return false;}
    let forceOk=foldl(q.forces,true,fn(f)=>fn(ok)=>ok && validForce(f) && group.find(q.bodies,f.body).id!="");
    return forceOk && foldl(q.bodies,true,fn(b)=>fn(ok)=>ok && validBody(b));
}
fn paintInitial(q:Config,defs:List<coat.Channel>)->Result<List<boxpaint.Face>,String> {
    var faces:List<boxpaint.Face>=[];
    var ok:Bool=true;
    for edit in q.paints {
        let next=boxpaint.apply(faces,group.find(q.bodies,edit.body),defs,edit);
        ok=ok && next.fold(fn(x)=>true,fn(e)=>false);
        faces=next.fold(fn(x)=>x,fn(e)=>faces);
    }
    if !ok {return Err("Invalid initial box surface state");}
    return Ok(faces);
}
// KIT.world.mechanics.create
pub fn create(q:Config)->Result<Rig,String> {
    if !valid(q) {return Err("Invalid mechanical world");}
    let plan=gear.compile(q.joints,q.bodies)?;
    let defs=coat.channels(q.channels)?;
    let atlas=paintInitial(q,defs)?;
    let richer=local(q) || length(q.deformables)>0 || foldl(q.bodies,false,fn(b)=>fn(v)=>v || !b.simple || b.bend!=None);
    let continuous=q.mode=="continuous" || (q.mode=="auto" && (richer || q.measure || q.impacts));
    return Ok(Rig{config:q,plan:plan,defs:defs,atlas:atlas,continuous:continuous,advanced:continuous || richer});
}
pub fn initial(rig:Rig)->State {
    let joints=gear.initial(rig.plan);
    let bodies=rig.config.bodies;
    let posed=gear.place(rig.plan,joints,bodies,bodies,bodies,0f64);
    return State{..empty(),bodies:posed,joints:joints,atlas:rig.atlas};
}
pub fn poses(s:State)->List<cloth.Pose> {
    return s.bodies.map(fn(b)=>cloth.Pose{entity:b.entity,socket:"",point:b.position,rotation:b.rotation});
}
fn obstruction(b:group.Body)->cloth.Obstacle {
    if b.bend!=None {return cloth.solid(b.id,group.geometry(b));}
    if b.simple {return cloth.box(b.id,b.position,hull.half(b.parts),b.rotation);}
    let shape=b.parts.at_or(0,hull.empty());
    if length(b.parts)==1 && shape.radius>0f64 {
        let cap=hull.transform(shape,b.position,b.rotation);
        return cloth.capsule(b.id,cap.points.at_or(0,b.position),cap.points.at_or(1,b.position),cap.radius);
    }
    return cloth.solid(b.id,group.geometry(b));
}
pub fn obstacles(s:State)->List<cloth.Obstacle> {return s.bodies.map(fn(b)=>obstruction(b));}
pub fn body(s:State,key:String)->group.Body {return group.find(s.bodies,key);}
pub fn joint(s:State,key:String)->gear.Joint {
    return foldl(s.joints,gear.missing(),fn(j)=>fn(old)=>if j.id==key {j} else {old});
}
fn obstaclesExcept(s:State,exclude:List<String>)->cloth.Fields {
    let active=s.bodies.filter(fn(b)=>!has(exclude,b.id) && !has(exclude,b.entity));
    return cloth.Fields{..cloth.fields(),obstacles:active.map(fn(b)=>obstruction(b))};
}
pub fn clearance(s:State,p:r.Point,exclude:List<String>)->cloth.Sample {
    return cloth.probe(obstaclesExcept(s,exclude),p);
}
pub fn gravityRay(s:State,origin:r.Point,axis:r.Point,span:f64,exclude:List<String>)->c.Surface {
    let fields=obstaclesExcept(s,exclude);
    return c.gravityRay(fn(p)=>cloth.probe(fields,p).clearance,origin,axis,span);
}
fn seat(b:group.Body,ray:c.Ray,part:u32)->c.Hit {
    return c.Hit{..c.absent(),hit:true,shape:b.id,entity:b.entity,material:b.material,index:part,normal:ray.normal,point:ray.point};
}
fn supportsBody(rows:List<c.Hit>,b:group.Body,p:r.Point,lo:f64,hi:f64,slope:f64)->List<c.Hit> {
    if b.simple && b.bend==None {
        let hit=column(b,p.x,p.z,lo,hi);
        return if hit.hit && hit.normal.y>slope {c.insert(rows,hit)} else {rows};
    }
    var out:List<c.Hit>=rows;
    for hit in hull.columns(group.geometry(b),p.x,p.z,lo,hi) {
        if hit.ray.normal.y>slope {out=c.insert(out,seat(b,hit.ray,hit.part));}
    }
    return out;
}
pub fn support(s:State,p:r.Point,low:f64,high:f64)->Result<List<c.Hit>,String> {
    if !is_finite(low) || !is_finite(high) || low>high {return Err("Invalid support interval");}
    let rows:List<c.Hit>=[];
    return Ok(foldl(s.bodies,rows,fn(b)=>fn(acc)=>supportsBody(acc,b,p,low,high,0.25f64)));
}
// A query of the whole system also exposes its floor. The body-only
// column query above stays available for individual mechanical probes.
pub fn supportAt(rig:Rig,s:State,p:r.Point,low:f64,high:f64)->Result<List<c.Hit>,String> {
    let rows=support(s,p,low,high)?;
    if local(rig.config) {return Ok(rows);}
    let y=rig.config.ground;
    return Ok(if y>=low && y<=high {c.insert(rows,c.floorHit(p,y))} else {rows});
}
pub fn impulse(s:State,key:String,linear:r.Point,angular:r.Point)->Result<State,String> {
    let b=body(s,key);
    if b.id=="" || b.fixed || !group.finite(linear) || !group.finite(angular) {return Err("Invalid body impulse");}
    let next=group.Body{..b,velocity:g.mad(b.velocity,linear,1f64/b.mass),angular:g.mad(b.angular,angular,1f64/b.mass)};
    let bodies=buffer(s.bodies).set(group.index(s.bodies,key),next).freeze();
    return Ok(State{..s,bodies:bodies,queued:s.queued.concat([event("impulse",key)])});
}
pub fn detach(rig:Rig,s:State,key:String)->Result<State,String> {
    let joints=gear.detach(rig.plan,s.joints,key)?;
    let item=rig.plan.spec.at_or(gear.finds(rig.plan.spec,key,false),gear.empty());
    let note=Event{..event("detached",item.child),joint:key};
    return Ok(State{..s,joints:joints,queued:s.queued.concat([note])});
}
pub fn stamp(rig:Rig,s:State,edit:boxpaint.Edit)->Result<State,String> {
    let atlas=boxpaint.apply(s.atlas,body(s,edit.body),rig.defs,edit)?;
    let chart=boxpaint.find(atlas,edit.body,edit.side).chart;
    let note=Event{..event("surface-stamped",edit.body),face:edit.side,channel:edit.stamp.channel,chart:chart.id};
    return Ok(State{..s,atlas:atlas,queued:s.queued.concat([note])});
}
fn rescale(b:group.Body,q:group.Bend,half:r.Point)->group.Bend {
    let ratio=c.dim(half,q.axis)/c.dim(hull.half(b.parts),q.axis);
    return group.Bend{..q,offsets:q.offsets.map(fn(p)=>r.scale(p,ratio))};
}
pub fn reshape(s:State,key:String,half:r.Point)->Result<State,String> {
    let b=body(s,key);
    if !b.simple || !group.finite(half) || c.min3(half.x,half.y,half.z)<0.005f64 ||
        c.max3(half.x,half.y,half.z)>10000f64 {return Err("Invalid box dimensions");}
    let bend:Option<group.Bend>=b.bend.fold(fn(q)=>Some(rescale(b,q,half)),fn(u)=>None);
    let next=group.Body{..b,parts:[hull.box(half)],bend:bend};
    let bodies=buffer(s.bodies).set(group.index(s.bodies,key),next).freeze();
    return Ok(State{..s,bodies:bodies,queued:s.queued.concat([event("body-reshaped",key)])});
}

record Floor {point:r.Point,normal:r.Point,id:String,material:String,friction:f64,}
fn up()->r.Point {return r.point(0f64,1f64,0f64);}
fn closerSeat(best:Floor,b:group.Body,q:hull.Entry,origin:r.Point,axis:r.Point)->Floor {
    if r.dot(q.ray.normal,axis)<=0.4f64 {return best;}
    if best.id!="" && q.ray.t>=r.dot(r.sub(origin,best.point),axis) {return best;}
    return Floor{id:b.id,material:b.material,point:q.ray.point,normal:q.ray.normal,friction:b.friction};
}
fn localSeat(s:State,point:r.Point,radius:f64,root:String,axis:r.Point)->Floor {
    let origin=g.mad(point,axis,0.045f64);
    let down=r.scale(axis,-1f64);
    var best:Floor=Floor{id:"",material:"",point:point,normal:axis,friction:-1f64};
    for b in s.bodies {
        if b.root!=root {
            let hits=hull.ray(group.geometry(b),origin,down,radius+0.125f64);
            best=foldl(hits,best,fn(q)=>fn(old)=>closerSeat(old,b,q,origin,axis));
        }
    }
    return best;
}
fn wheelSeat(rig:Rig,s:State,fields:List<group.Sheet>,point:r.Point,radius:f64,root:String,axis:r.Point)->Floor {
    if local(rig.config) {return localSeat(s,point,radius,root,axis);}
    let cfg=rig.config;
    let floor=Floor{id:"ground",material:"ground",friction:cfg.friction,normal:up(),point:r.point(point.x,cfg.ground,point.z)};
    if !rig.advanced {return floor;}
    let lo=point.y-radius-0.09f64;
    let hi=point.y+0.04f64;
    var result:Floor=floor;
    for b in s.bodies {
        if b.root!=root {
            for hit in supportsBody([],b,point,lo,hi,0.4f64) {
                if hit.point.y>result.point.y {
                    result=Floor{id:b.id,material:b.material,normal:hit.normal,point:hit.point,friction:b.friction};
                }
            }
        }
    }
    for sheet in fields {
        for hit in c.columns(sheet.surfaces,point.x,point.z,lo,hi,"") {
            if hit.normal.y>0.4f64 && hit.point.y>result.point.y {
                result=Floor{id:hit.shape,material:hit.material,normal:hit.normal,point:hit.point,friction:-1f64};
            }
        }
    }
    return result;
}
fn place(body:group.Body,local:r.Point)->r.Point {
    let p=group.bendOf(body).fold(fn(q)=>hull.bendPoint(q,local),fn(u)=>local);
    return r.add(body.position,r.apply(body.rotation,p));
}
fn trackWheel(rig:Rig,s:State,previous:State,fields:List<group.Sheet>,field:c.Field,f:Force,rows:Buffer<Track>)->Buffer<Track> {
    if f.kind!="wheel" {return rows;}
    let b=body(s,f.body);
    let p=place(b,f.at);
    let old=place(body(previous,f.body),f.at);
    let axis=atPoint(rig,field,p).up;
    let travel=g.len(c.tangent(r.sub(p,old),axis));
    if travel<=1e-5f64 {return rows;}
    let floor=wheelSeat(rig,s,fields,p,f.radius,b.root,axis);
    if floor.id=="" || r.dot(r.sub(p,floor.point),axis)>f.radius+0.09f64 {return rows;}
    return rows.push(Track{entity:b.entity,point:floor.point,support:floor.id,material:floor.material,weight:travel,wheel:f.id});
}
fn tracks(rig:Rig,s:State,previous:State,fields:List<group.Sheet>,field:c.Field)->List<Track> {
    var rows:Buffer<Track>=Buffer.empty();
    for f in rig.config.forces {
        rows=trackWheel(rig,s,previous,fields,field,f,rows);
    }
    return rows.freeze();
}
pub fn traffic(s:State)->List<cloth.Traffic> {
    return s.tracks.map(fn(q)=>cloth.Traffic{support:q.support,point:q.point,weight:q.weight});
}
record Effort {force:r.Point,torque:r.Point,rolling:Bool,}
fn none()->Effort {return Effort{force:r.zero(),torque:r.zero(),rolling:false};}
fn applied(v:Effort,body:group.Body,p:r.Point,load:r.Point,wheel:Bool,rolling:Bool,axis:r.Point)->Effort {
    let torque=r.cross(r.sub(p,body.position),load);
    let added=if wheel {r.scale(axis,r.dot(torque,axis))} else {torque};
    return Effort{force:r.add(v.force,load),torque:r.add(v.torque,added),rolling:v.rolling || rolling};
}
fn coefficient(a:f64,b:f64)->f64 {return if a>=0f64 && b>=0f64 {sqrt(a*b)} else {r.max(a,b)};}
fn traction(rig:Rig,s:State,fields:List<group.Sheet>,f:Force,vector:r.Point,throttle:f64,prev:Effort,frame:c.Gravity)->Effort {
    let b=body(s,f.body);
    let p=place(b,f.at);
    let floor=wheelSeat(rig,s,fields,p,f.radius,b.root,frame.up);
    if floor.id=="" || r.dot(r.sub(p,floor.point),frame.up)>f.radius+0.08f64 {return prev;}
    let mu=coefficient(b.friction,floor.friction);
    let fallback=if local(rig.config) {g.perp(frame.up)} else {r.point(1f64,0f64,0f64)};
    let direction=g.norm(c.tangent(vector,frame.up),fallback);
    let limit=mu*b.mass*r.max(0f64,-r.dot(frame.acceleration,frame.up));
    let force=f.magnitude*throttle;
    let amount=if mu>=0f64 {g.clamp(force,-limit,limit)} else {force};
    return applied(prev,body(s,b.root),p,r.scale(direction,amount),true,mu>=0f64,frame.up);
}
fn buoyancy(frame:c.Gravity,f:Force,q:Reading,point:r.Point)->r.Point {
    if !q.sampled {return r.zero();}
    let rho=if f.density>=0f64 {f.density} else {q.density};
    if f.displacement>0f64 && (rho<0f64 || !is_finite(rho)) {return r.zero();}
    let depth=q.surface.fold(fn(y)=>y-point.y,fn(u)=>q.depth);
    if !is_finite(depth) {return r.zero();}
    let lift=if f.displacement>0f64 {rho*f.displacement*r.max(0f64,-r.dot(frame.acceleration,frame.up))} else {f.magnitude};
    return r.scale(frame.up,lift*frame.buoyancy*r.sat(depth/f.radius));
}
fn sail(b:group.Body,point:r.Point,axis:r.Point,q:Reading,amount:f64)->r.Point {
    if !q.sampled {return r.zero();}
    let relative=r.sub(q.wind,c.contact_velocity(b.velocity,b.angular,point,b.position));
    let speed=r.dot(axis,relative);
    return r.scale(axis,r.max(amount,0f64)*speed*g.abs(speed));
}
fn drive(rig:Rig,s:State,input:Input,f:Force,b:group.Body,prev:Effort,frame:c.Gravity)->Effort {
    let q=foldl(input.forces,reading(f.id),fn(sample)=>fn(old)=>if sample.id==f.id {sample} else {old});
    let throttle=g.clamp(if q.override {q.input} else {f.input},-1f64,1f64);
    let axis=r.apply(b.rotation,g.norm(f.axis,up()));
    if f.kind=="wheel" {return traction(rig,s,input.fields,f,axis,throttle,prev,frame);}
    let p=place(b,f.at);
    let amount=f.magnitude*throttle;
    let load=if f.kind=="sail" {sail(b,p,axis,q,amount)}
        else {if f.kind=="buoyancy" {buoyancy(frame,f,q,p)} else {r.scale(axis,amount)}};
    return applied(prev,body(s,b.root),p,load,false,false,up());
}
fn entity(s:State,id:String)->group.Body {
    return foldl(s.bodies,group.blank(),fn(b)=>fn(first)=>if b.entity==id && first.id=="" {b} else {first});
}
fn effort(rig:Rig,s:State,input:Input,b:group.Body,field:c.Field)->Effort {
    var result:Effort=none();
    for q in input.routed {
        if entity(s,q.entity).root==b.id {result=applied(result,b,q.point,q.force,false,false,up());}
    }
    for f in rig.config.forces {
        let child=body(s,f.body);
        if child.root==b.id {result=drive(rig,s,input,f,child,result,atPoint(rig,field,place(child,f.at)));}
    }
    return result;
}
fn spin(b:group.Body,dt:f64)->group.Body {
    if b.id!=b.root || b.fixed {return b;}
    let speed=g.len(b.angular);
    if speed<=1e-9f64 {return b;}
    let turn=g.rot(g.norm(b.angular,up()),speed*dt);
    return group.Body{..b,rotation:r.multiply(turn,b.rotation)};
}
fn accelerated(rig:Rig,b:group.Body,mass:f64,q:Effort,dt:f64,frame:c.Gravity)->group.Body {
    let cfg=rig.config;
    let drag=math.exp(-cfg.drag*dt);
    let half=hull.half(b.parts);
    let inertia=r.max(0.01f64,mass*r.dot(half,half)*0.3f64);
    let accel=g.mad(cfg.gravity,q.force,1f64/mass);
    let velocity=if local(cfg) {c.advance(frame.acceleration,frame.angularVelocity,b.velocity,dt,r.scale(q.force,1f64/mass))}
        else {g.mad(b.velocity,accel,dt)};
    let v=r.scale(velocity,drag);
    let omega=r.scale(g.mad(b.angular,q.torque,dt/inertia),drag);
    let next=group.Body{..b,velocity:v,angular:omega};
    return if rig.advanced {next} else {spin(group.Body{..next,position:g.mad(b.position,v,dt)},dt)};
}
fn integrate(rig:Rig,s:State,input:Input,dt:f64,field:c.Field)->group.Prepared {
    let cfg=rig.config;
    let opts=group.Options{..group.options(),floor:!local(cfg),ground:cfg.ground,friction:cfg.friction,measure:cfg.measure,fabric:input.fields};
    let base=group.ready(group.sorted(s.bodies),opts);
    var rows:Buffer<group.Body>=Buffer.empty();
    var rolling:Buffer<String>=Buffer.empty();
    var i:u32=0;
    for b in base.bodies {
        if b.id==b.root && !b.fixed {
            let q=effort(rig,s,input,b,field);
            if q.rolling {rolling=rolling.push(b.id);}
            rows=rows.push(accelerated(rig,b,group.binding(base,i).mass,q,dt,atPoint(rig,field,b.position)));
        } else {rows=rows.push(b);}
        i=i+1;
    }
    return group.Prepared{..base,bodies:rows.freeze(),opts:group.Options{..opts,rolling:rolling.freeze()}};
}

fn mounted(rig:Rig,previous:State,joints:List<gear.Joint>,p:group.Prepared,dt:f64)->group.Prepared {
    let rows=gear.place(rig.plan,joints,p.bodies,rig.config.bodies,previous.bodies,dt);
    return group.Prepared{..p,bodies:rows};
}
record Lift {height:f64,friction:f64,}
fn lifted(rig:Rig,p:group.Prepared,root:group.Body)->group.Body {
    if root.id!=root.root || root.fixed {return root;}
    var high:Lift=Lift{height:0f64,friction:-1f64};
    for b in p.bodies {
        if b.root==root.id {
            let depth=rig.config.ground-group.envelope(b).bounds.low.y;
            if depth>high.height {high=Lift{height:depth,friction:b.friction};}
        }
    }
    let threshold=if rig.advanced {1e-8f64} else {0f64};
    if high.height<=threshold {return root;}
    let approach=r.max(0f64,-root.velocity.y);
    let rebound=g.mad(root.velocity,up(),1.12f64*approach);
    let v=if has(p.opts.rolling,root.id) {rebound}
        else {group.groundDrag(rebound,1.12f64*approach,high.friction,p.opts.friction)};
    return group.Body{..root,position:g.mad(root.position,up(),high.height),velocity:v,angular:r.scale(root.angular,0.86f64)};
}
fn translate(b:group.Body,key:String,shift:r.Point)->group.Body {
    if b.root!=key {return b;}
    let speed=r.dot(b.velocity,shift);
    let v=if b.id==key && speed<0f64 {g.mad(b.velocity,shift,-1.15f64*speed/r.dot(shift,shift))} else {b.velocity};
    return group.Body{..b,position:r.add(b.position,shift),velocity:v};
}
fn halfBox(b:group.Body)->r.Point {
    let bounds=group.envelope(b).bounds;
    return r.scale(r.sub(bounds.high,bounds.low),0.5f64);
}
fn least(d:r.Point)->r.Point {
    if d.x<=d.y && d.x<=d.z {return r.point(d.x,0f64,0f64);}
    return if d.y<=d.z {r.point(0f64,d.y,0f64)} else {r.point(0f64,0f64,d.z)};
}
// The default simple-box path is a single ordered overlap pass, with
// separate vertical and pair restitution. Continuous rigs use pu41.
fn discretePair(p:group.Prepared,i:u32,j:u32)->group.Prepared {
    let a=group.binding(p,i);
    let b=group.binding(p,j);
    let denom=a.inverse+b.inverse;
    if a.root==b.root || denom==0f64 {return p;}
    let left=group.bodyAt(p,i);
    let right=group.bodyAt(p,j);
    let d=r.sub(right.position,left.position);
    let overlap=r.sub(r.add(halfBox(left),halfBox(right)),r.point(g.abs(d.x),g.abs(d.y),g.abs(d.z)));
    if c.min3(overlap.x,overlap.y,overlap.z)<=1e-6f64 {return p;}
    let axis=least(overlap);
    let sep=r.scale(axis,if r.dot(axis,d)<0f64 {-1f64/denom} else {1f64/denom});
    let da=r.scale(sep,-a.inverse);
    let db=r.scale(sep,b.inverse);
    let bodies=p.bodies.map(fn(row)=>translate(translate(row,left.root,da),right.root,db));
    return group.Prepared{..p,bodies:bodies};
}
fn discrete(p:group.Prepared)->group.Prepared {
    let n=length(p.bodies);
    if n<2 {return p;}
    return repeat_until(n-1,p,fn(q)=>false,fn(i)=>fn(q)=>
        repeat_until(n-1-i,q,fn(t)=>false,fn(k)=>fn(t)=>discretePair(t,i,i+1+k)));
}
fn oriented(b:group.Body,dt:f64,axes:List<Alignment>,axis:r.Point)->group.Body {
    let rotated=spin(b,dt);
    if b.id!=b.root || b.fixed {return rotated;}
    let rate=foldl(axes,0f64,fn(q)=>fn(v)=>if b.id==q.body {q.rate} else {v});
    if rate==0f64 {return rotated;}
    let turn=c.turn(r.apply(rotated.rotation,up()),axis,-math.expm1(-rate*dt));
    return group.Body{..rotated,rotation:r.multiply(turn,rotated.rotation)};
}
fn flight(rig:Rig,p:group.Prepared,dt:f64)->group.Prepared {
    if !rig.advanced {return p;}
    let q=group.settle(p,rig.config.iterations);
    let s=if rig.continuous {group.sweep(q,dt,rig.config.iterations)} else {group.move(q,dt)};
    return s;
}
fn rotate(rig:Rig,s:group.Prepared,dt:f64,field:c.Field)->group.Prepared {
    if !rig.advanced {return s;}
    return group.Prepared{..s,bodies:s.bodies.map(fn(b)=>oriented(b,dt,rig.config.align,atPoint(rig,field,b.position).up))};
}
fn liftAndMount(rig:Rig,s:State,pass:group.Prepared,joints:List<gear.Joint>,dt:f64)->group.Prepared {
    let turned=mounted(rig,s,joints,pass,dt);
    if local(rig.config) {return turned;}
    let raised=group.Prepared{..turned,bodies:turned.bodies.map(fn(b)=>lifted(rig,turned,b))};
    return mounted(rig,s,joints,raised,dt);
}
fn resolve(rig:Rig,s:State,pass:group.Prepared,joints:List<gear.Joint>,dt:f64)->group.Prepared {
    let floor=liftAndMount(rig,s,pass,joints,dt);
    let end=if rig.advanced {group.settle(floor,rig.config.iterations)} else {discrete(floor)};
    return mounted(rig,s,joints,end,dt);
}
fn notices(rig:Rig,s:State,joints:List<gear.Joint>)->List<Event> {
    var rows:List<Event>=s.queued;
    for i in rig.plan.drives {
        let now=joints.at_or(i,gear.missing());
        let old=s.joints.at_or(i,gear.missing());
        let b=rig.plan.spec.at_or(i,gear.empty()).child;
        if now.limited && !old.limited {rows=rows.concat([Event{..event("motor-power-limited",b),joint:now.id}]);}
        if now.stalled && !old.stalled {rows=rows.concat([Event{..event("machine-stall",b),joint:now.id}]);}
    }
    return rows;
}
fn validInput(q:Input)->Bool {
    let loads=foldl(q.routed,true,fn(v)=>fn(ok)=>ok && group.finite(v.force) && group.finite(v.point));
    let signals=foldl(q.drives,true,fn(v)=>fn(ok)=>ok && is_finite(v.value) && is_finite(v.load) && is_finite(v.power));
    return loads && signals && foldl(q.forces,true,fn(v)=>fn(ok)=>ok && is_finite(v.input) && group.finite(v.wind) && is_finite(v.depth));
}
fn atPoint(rig:Rig,field:c.Field,p:r.Point)->c.Gravity {
    if local(rig.config) {return c.sampleField(field,p);}
    return c.Gravity{acceleration:rig.config.gravity,angularVelocity:r.zero(),up:up(),buoyancy:1f64};
}
fn resolved(rig:Rig,s:State,q:group.Prepared,joints:List<gear.Joint>)->State {
    let bodies=s.bodies.map(fn(b)=>group.find(q.bodies,b.id));
    return State{..s,bodies:bodies,joints:joints,impacts:q.impacts,limited:q.limited,loads:q.loads,
        events:notices(rig,s,joints),queued:[]};
}
pub fn stepField(rig:Rig,s:State,input:Input,dt:f64,field:c.Field)->Result<State,String> {
    if !local(rig.config) || !c.validField(field) {return Err("Invalid local gravity field");}
    let cfg=Config{..rig.config,gravityField:Some(field)};
    return step(Rig{..rig,config:cfg},s,input,dt);
}
pub fn step(rig:Rig,s:State,input:Input,dt:f64)->Result<State,String> {
    if !(dt>0f64) || !is_finite(dt) || !validInput(input) {return Err("Invalid mechanics step");}
    let field=rig.config.gravityField.fold(fn(f)=>f,fn(u)=>c.uniform(rig.config.gravity));
    let gravity=s.bodies.map(fn(b)=>atPoint(rig,field,b.position).acceleration);
    let joints=gear.advanceLocal(rig.plan,s.joints,s.bodies,input.drives,gravity,dt)?;
    let first=gear.place(rig.plan,joints,s.bodies,rig.config.bodies,s.bodies,dt);
    let start=State{..s,bodies:first,joints:joints};
    let moving=flight(rig,integrate(rig,start,input,dt,field),dt);
    let q=resolve(rig,s,rotate(rig,moving,dt,field),joints,dt);
    let next=resolved(rig,s,q,joints);
    return Ok(State{..next,tracks:tracks(rig,next,s,input.fields,field)});
}

fn intactBody(original:group.Body,b:group.Body)->Bool {
    if !group.valid(b) || original.id!=b.id || original.simple!=b.simple || original.entity!=b.entity {return false;}
    if b.bend!=None && original.bend==None {return false;}
    if !b.simple {return b.parts==original.parts;}
    let half=hull.half(b.parts);
    return c.min3(half.x,half.y,half.z)>0f64 && b.parts==[hull.box(half)];
}
fn validImpacts(rig:Rig,s:State)->Bool {
    if length(s.impacts)>64 || (!rig.continuous && (s.limited || length(s.impacts)!=0)) {return false;}
    var good:Bool=true;
    for q in s.impacts {
        if body(s,q.a).id=="" || (q.b!="" && body(s,q.b).id=="") || !group.finite(q.normal) ||
            !is_finite(q.speed) || !is_finite(q.at) || q.at<0f64 || q.at>1f64 {good=false;}
        if rig.config.measure && (!q.measured || !group.finite(q.point) || !group.finite(q.slip) ||
            !group.finite(q.impulse) || (q.basis!="overlap" && q.basis!="surface" && q.basis!="ground")) {good=false;}
    }
    return good;
}
pub fn restore(rig:Rig,s:State)->Result<State,String> {
    let cfg=rig.config;
    if length(s.bodies)!=length(cfg.bodies) || length(s.joints)!=length(cfg.joints) {return Err("Invalid saved assembly");}
    if !validImpacts(rig,s) || !boxpaint.valid(s.atlas,s.bodies,rig.defs) {return Err("Invalid saved contacts or box surfaces");}
    let rows=cfg.bodies.map(fn(b)=>body(s,b.id));
    let joints=cfg.joints.map(fn(j)=>joint(s,j.id));
    var ok:Bool=true;
    for b in cfg.bodies {if !intactBody(b,body(s,b.id)) {ok=false;}}
    for j in joints {
        if j.id=="" || !is_finite(j.value) || !is_finite(j.speed) || !is_finite(j.networkLoad) {ok=false;}
    }
    for q in s.loads {
        if !group.finite(q.impulse) || !group.finite(q.point) || !group.finite(q.weights) ||
            body(s,q.body).id=="" || !has(cfg.deformables,q.system) {ok=false;}
    }
    if !ok {return Err("Invalid mechanical checkpoint");}
    return Ok(State{..s,bodies:rows,joints:joints,queued:[]});
}

// pu4-world-mechanics. Unlike walkable support, a single-body column has
// no slope threshold. Keep the first exposed part even on a steep face.
pub fn distance(b:group.Body,p:r.Point)->f64 {
    return cloth.gap(obstruction(b),p);
}
pub fn column(b:group.Body,x:f64,z:f64,lo:f64,hi:f64)->c.Hit {
    if b.simple && b.bend==None {
        let ray=c.box_column(b.rotation,b.position,hull.half(b.parts),r.point(x,hi,z),lo);
        return if ray.hit {seat(b,ray,0)} else {c.absent()};
    }
    let rows=hull.columns(group.geometry(b),x,z,lo,hi);
    return rows.map(fn(q)=>seat(b,q.ray,q.part)).at_or(0,c.absent());
}
record RayHit {hit:Bool,distance:f64,surface:c.Hit,}
pub fn raycast(s:State,origin:r.Point,direction:r.Point,span:f64,exclude:List<String>)->Result<RayHit,String> {
    let size=g.len(direction);
    if !is_finite(size) || size<=1e-8f64 || !(span>=0f64 && span<=1e5f64) {return Err("Invalid mechanical ray");}
    let axis=r.scale(direction,1f64/size);
    var best:RayHit=RayHit{hit:false,distance:span,surface:c.absent()};
    for b in s.bodies {
        if !has(exclude,b.id) && !has(exclude,b.entity) {
            for q in hull.ray(group.geometry(b),origin,axis,best.distance) {
                if !best.hit || q.ray.t<best.distance {
                    best=RayHit{hit:true,distance:q.ray.t,surface:seat(b,q.ray,q.part)};
                }
            }
        }
    }
    return Ok(best);
}

fn magnitude(p:r.Point)->f64 {return r.max(g.abs(p.x),r.max(g.abs(p.y),g.abs(p.z)));}
fn region(b:group.Body)->Option<hull.Bounds> {
    let bounds=group.envelope(b).bounds;
    if !is_finite(magnitude(bounds.low)) || !is_finite(magnitude(bounds.high)) {return None;}
    if !b.simple || b.bend!=None {return Some(bounds);}
    let matrix=r.multiply(b.rotation,r.transpose(b.rotation));
    let id=r.identity();
    let xy=r.max(magnitude(r.sub(matrix.x,id.x)),magnitude(r.sub(matrix.y,id.y)));
    let error=r.max(xy,magnitude(r.sub(matrix.z,id.z)));
    if error>1e-9f64 {return None;}
    let scale=r.max(1f64,r.max(magnitude(b.position),magnitude(r.sub(bounds.high,b.position))));
    let pad=scale*(1e-12f64+8f64*error);
    let v=r.point(pad,pad,pad);
    return Some(hull.Bounds{low:r.sub(bounds.low,v),high:r.add(bounds.high,v)});
}
fn sameShape(a:group.Body,b:group.Body)->Bool {
    return a.id==b.id && a.entity==b.entity && a.position==b.position && a.rotation==b.rotation &&
        a.simple==b.simple && a.parts==b.parts && a.bend==b.bend;
}
pub fn changedBounds(before:State,after:State)->Option<List<hull.Bounds>> {
    let keys=before.bodies.map(fn(b)=>b.id);
    let added=after.bodies.filter(fn(b)=>!has(keys,b.id)).map(fn(b)=>b.id);
    var out:List<hull.Bounds>=[];
    var count:u32=0;
    for id in keys.concat(added) {
        let a=body(before,id);
        let b=body(after,id);
        if !sameShape(a,b) {
            for q in [a,b] {
                if q.id!="" {
                    count=count+1;
                    out=out.concat(region(q).fold(fn(v)=>[v],fn(e)=>[]));
                }
            }
        }
    }
    if count!=length(out) {return None;}
    return Some(out);
}

// Use current world pose to choose the face, then read the persisted chart.
// Unpainted bodies do not allocate an atlas as a side effect of rendering.
pub fn materialAt(s:State,id:String,p:r.Point,n:r.Point,base:boxpaint.Material,palette:List<r.Point>)->Result<boxpaint.Material,String> {
    let b=body(s,id);
    if b.id=="" {return Err("Unknown mechanical body");}
    if boxpaint.find(s.atlas,id,"+x").body=="" {return Ok(base);}
    return boxpaint.materialSampler(s.atlas,id,boxpaint.frameNormal(b,p,n),base,palette);
}

// The retained form carries one payload per storage key. Rest addresses
// stay on the face, including faces whose original body has been pruned.
record Saved {state:State,surfaces:boxpaint.Archive,}
pub fn retain(rig:Rig,s:State)->Result<Saved,String> {
    let surfaces=boxpaint.retain(s.atlas,s.bodies,rig.defs)?;
    return Ok(Saved{state:State{..s,atlas:[]},surfaces:surfaces});
}
pub fn open(rig:Rig,q:Saved)->Result<State,String> {
    if length(q.state.atlas)!=0 {return Err("Duplicate saved surface atlas");}
    let atlas=boxpaint.open(q.surfaces,q.state.bodies,rig.defs)?;
    return restore(rig,State{..q.state,atlas:atlas});
}
// pu4 readSurface supports an explicit body or a target entity. An
// authored UV overrides the world point and requires an explicit face.
pub fn surfaceState(s:State,key:String,byEntity:Bool,face:String,uv:Option<coat.UV>,point:Option<r.Point>)->Result<boxpaint.Reading,String> {
    let b=if byEntity {entity(s,key)} else {body(s,key)};
    if b.id=="" || !b.simple {return Err("Body has no box surface");}
    if face!="" && !boxpaint.isFace(face) {return Err("Unknown body surface face");}
    if uv!=None {
        let p=boxpaint.Location{face:face,uv:uv.fold(fn(q)=>q,fn(u)=>coat.uv(0f64,0f64))};
        return boxpaint.sample(s.atlas,b.id,p);
    }
    if point==None {return Err("Expected a face and UV or a world point");}
    let at=point.fold(fn(q)=>q,fn(u)=>r.zero());
    return boxpaint.sample(s.atlas,b.id,boxpaint.frame(b,at,face));
}
