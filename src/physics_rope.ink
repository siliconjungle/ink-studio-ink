module StudioPhysicsRope;
import "physics_solver.ink" as solver;
import "physics_xpbd.ink" as xp;
import "physics_cloth.ink" as cloth;
import "animation_motion.ink" as motion;
import "js_math.ink" as math;
import "geometry_math.ink" as g;
import "rig.ink" as r;

// ku-motion K.rope. The trailing chain measures damping per 60 Hz frame.
// Preserve the authored rest vectors for rotating ties, even after reset.
record Settings {gravity:f64,damp:f64,stiff:f64,thick:f64,floor:Bool,}
pub fn settings()->Settings {return Settings{gravity:9f64,damp:0.92f64,stiff:0f64,thick:0f64,floor:false};}
record Tail {sim:solver.Simulation,rest:List<r.Point>,thick:f64,time:f64,}
pub fn trailing(points:List<r.Point>,o:Settings)->Result<Tail,String> {
    if length(points)==0 || !solver.valid(points,length(points)) || o.damp<0f64 {return Err("Invalid trailing rope");}
    let nodes=points.map(fn(p)=>solver.point(p,1f64,0.001f64));
    let spans=xp.ropeLinks(length(nodes),0f64,0f64,0f64,false);
    let links=spans.map(fn(l)=>solver.join(nodes,l.a,l.b,0f64,0f64));
    let pin=solver.pin(0,points.at_or(0,r.zero()));
    let ties:List<solver.Target>=if o.stiff>0f64 {
        points.drop(1).map_indexed(fn(i)=>fn(p)=>solver.tie(i+1,p,motion.compliance(o.stiff)))
    } else {[]};
    let net=solver.Net{..solver.empty(),points:nodes,links:links,pins:[pin],ties:ties};
    let opts=solver.Options{..solver.defaults(),gravity:r.point(0f64,-o.gravity,0f64),damp:-60f64*math.log(o.damp),
        substeps:2,field:o.floor,thick:0f64};
    return Ok(Tail{sim:solver.sim(net,opts),rest:points,thick:o.thick,time:0f64});
}
fn targets(chain:Tail,anchor:r.Point,frame:r.Matrix)->solver.Drive {
    let root=chain.rest.at_or(0,r.zero());
    let ties=chain.sim.net.ties.map(fn(t)=>motion.rest_goal(anchor,frame,t.at,root));
    return solver.Drive{..solver.idle(),pins:[anchor],ties:ties};
}
fn begin(chain:Tail,anchor:r.Point,frame:r.Matrix,dt:f64,samples:List<f64>)->Tail {
    let drive=targets(chain,anchor,frame);
    let h=xp.timestep(dt,2,false,chain.sim.options.damp);
    let first=solver.cached(chain.sim,drive.pins,h.h,samples);
    let moved=solver.solve(first,h,chain.time+h.h,drive);
    let next=solver.resolved(moved,h.h);
    let last=solver.solve(next,h,chain.time+dt,drive);
    return Tail{..chain,sim:last,time:chain.time+dt};
}
fn finish(t:Tail,dt:f64,values:List<f64>)->Tail {
    let sim=solver.collideField(t.sim,values);
    return Tail{..t,sim:solver.resolved(sim,dt*0.5f64)};
}
pub fn follow(chain:Tail,seconds:f64,anchor:r.Point,frame:r.Matrix,floorAt:fn(f64,f64)->f64)->Tail {
    if seconds<=0f64 {return chain;}
    let dt=r.min(seconds,0.033f64);
    let query=if chain.sim.options.field && chain.sim.age>=6 {chain.sim.motion.positions} else {[]};
    let thick=chain.thick;
    let samples=query.map(fn(p)=>p.y-floorAt(p.x,p.z)-thick);
    let moved=begin(chain,anchor,frame,dt,samples);
    let probes=solver.probes(moved.sim,1);
    let values=probes.map(fn(p)=>p.y-floorAt(p.x,p.z)-thick);
    return finish(moved,dt,values);
}

// Hanging ropes and chain links share the cloth solver and splat format.
// Shared strands append to a network before simulation, then read its pose.
record Spec {
    from:r.Point,to:r.Point,n:u32,pinA:Bool,pinB:Bool,mass:f64,width:f64,slack:f64,
    compliance:f64,bend:f64,tear:f64,chain:Bool,sun:r.Point,ramp:List<u32>,
}
pub fn span(a:r.Point,b:r.Point)->Spec {
    return Spec{from:a,to:b,n:16,pinA:true,pinB:true,mass:0.05f64,width:0.025f64,slack:1.12f64,
        compliance:0f64,bend:0f64,tear:0f64,chain:false,sun:r.point(-0.5f64,0.7f64,0.5f64),ramp:[1,2,3]};
}
pub fn hanging(a:r.Point,size:f64)->Spec {
    return span(a,r.point(a.x,a.y-size,a.z));
}
record Strand {shared:Bool,spec:Spec,net:solver.Net,base:u32,segment:f64,per:u32,}
fn anchors(o:Spec,points:List<solver.Point>)->List<solver.Target> {
    var pins:List<solver.Target>=[];
    if o.pinA {pins=[solver.pin(0,xp.stored(o.from))];}
    if o.pinB {pins=pins.concat([solver.pin(o.n,points.at_or(o.n,solver.none()).rest)]);}
    return pins;
}
pub fn rope(o:Spec)->Result<Strand,String> {
    if o.n==0 || !(o.width>0f64 && o.mass>0f64) || length(o.ramp)==0 {return Err("Invalid strand");}
    let gap=g.dist(o.from,o.to);
    let size=gap*o.slack;
    let segment=size/f64_from_u32(o.n);
    let per:u32=if o.chain {10} else {g.unsigned(r.max(2f64,-floor(-segment/(o.width*1.6f64))))};
    let points=cloth.index(o.n+1).map(fn(i)=>solver.point(
        xp.hanging(o.from,o.to,f64_from_u32(i)/f64_from_u32(o.n),size,gap,!o.pinB),1f64/o.mass,o.width));
    let spans=xp.ropeLinks(o.n+1,o.compliance,o.tear,o.bend,false);
    let links=spans.map(fn(l)=>solver.join(points,l.a,l.b,l.compliance,l.ratio));
    let net=solver.Net{..solver.empty(),points:points,links:links,pins:anchors(o,points)};
    return Ok(Strand{shared:false,spec:Spec{..o,sun:g.norm(o.sun,r.zero())},net:net,base:0,segment:segment,per:per});
}
pub fn shared(prefix:solver.Net,s:Strand)->Strand {
    return Strand{..s,shared:true,base:length(prefix.points),net:solver.append(prefix,s.net)};
}
pub fn at(s:Strand,m:solver.Motion,index:u32)->r.Point {return m.positions.at_or(s.base+index,r.zero());}
record Segment {p:r.Point,d:r.Point,axis:r.Point,size:f64,lit:f64,}
fn segment(a:r.Point,b:r.Point,sun:r.Point)->Segment {
    let d=r.sub(b,a);
    let size=xp.nz(g.len(d),1e-6f64);
    let axis=r.scale(d,1f64/size);
    let l=r.dot(axis,sun);
    return Segment{p:a,d:d,axis:axis,size:size,lit:sqrt(r.max(0f64,1f64-l*l))};
}
fn stick(o:Spec,p:r.Point,axis:r.Point,width:f64,size:f64,light:f64)->cloth.Splat {
    let slot=g.unsigned(floor(r.max(0f64,r.min(0.999f64,light))*f64_from_u32(length(o.ramp))));
    return cloth.Splat{position:xp.stored(p),normal:axis,covariance:cloth.covariance(axis,width,size),color:o.ramp.at_or(slot,0)};
}
fn ring(o:Spec,q:Segment,k:u32,i:u32)->cloth.Splat {
    let pole=if g.abs(q.axis.y)<0.9f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)};
    let first=g.norm(r.cross(q.axis,pole),r.zero());
    let side=if rem_or(k,2,0)==1 {r.cross(q.axis,first)} else {first};
    let angle=f64_from_u32(i)/10f64*r.pi()*2f64;
    let a=g.cos(angle);
    let b=g.sin(angle);
    let center=g.mad(q.p,q.d,0.5f64);
    let p=g.mad(g.mad(center,q.axis,a*q.size*0.62f64),side,b*q.size*0.32f64);
    let tangent=g.norm(r.add(r.scale(q.axis,-b*0.62f64),r.scale(side,a*0.32f64)),r.zero());
    let light=0.25f64+0.6f64*q.lit*(0.6f64+0.4f64*g.abs(r.dot(r.cross(q.axis,side),o.sun)));
    return stick(o,p,tangent,o.width*0.55f64,q.size*0.22f64,light+choose(b>0f64,0.12f64,0f64));
}
fn thread(s:Strand,q:Segment,k:u32,i:u32)->cloth.Splat {
    let f=f64_from_u32(s.per);
    let j=k*s.per+i;
    let stripe=choose(rem_or(j,3,0)==0,-0.18f64,0f64)+0.1f64*g.sin(f64_from_u32(j)*1.7f64);
    let p=g.mad(q.p,q.d,(f64_from_u32(i)+0.5f64)/f);
    return stick(s.spec,p,q.axis,s.spec.width,q.size/f*0.75f64,0.2f64+0.7f64*q.lit+stripe);
}
pub fn draw(s:Strand,sim:solver.Simulation)->List<cloth.Splat> {
    var out:Buffer<cloth.Splat>=Buffer.empty();
    let slots=cloth.index(s.per);
    let limitRatio=xp.nz(s.spec.tear,99f64);
    for k in cloth.index(s.spec.n) {
        let q=segment(at(s,sim.motion,k),at(s,sim.motion,k+1),s.spec.sun);
        let hide=sim.torn>0 && q.size>s.segment*limitRatio;
        for i in slots {
            let dab=if s.spec.chain {ring(s.spec,q,k,i)} else {thread(s,q,k,i)};
            out=out.push(if hide {cloth.Splat{..dab,position:r.point(dab.position.x,-99f64,dab.position.z)}} else {dab});
        }
    }
    return out.freeze();
}

record Presentation {sim:solver.Simulation,dabs:List<cloth.Splat>,}
pub fn update(s:Strand,sim:solver.Simulation,seconds:f64,time:f64,d:solver.Drive)->Presentation {
    let next=if s.shared {sim} else {solver.step(sim,seconds,time,d)};
    return Presentation{sim:next,dabs:draw(s,next)};
}

// A carried group can be a lantern following the local Y axis of a chain,
// or a plank with X across two ropes and a third point defining its plane.
record Mount {at:u32,along:u32,across:Option<u32>,plank:Bool,}
record Carrier {mount:Mount,local:List<cloth.Splat>,}
record Frame {at:r.Point,rows:r.Matrix,}
fn frame(m:Mount,x:List<r.Point>)->Frame {
    let a=x.at_or(m.at,r.zero());
    let direction=g.norm(r.sub(x.at_or(m.along,a),a),r.zero());
    let fallback=if g.abs(direction.y)<0.9f64 {r.cross(direction,r.point(0f64,1f64,0f64))} else {r.point(1f64,0f64,0f64)};
    let across=m.across.fold(fn(i)=>r.sub(x.at_or(i,a),a),fn(u)=>fallback);
    let horizontal=g.norm(g.mad(across,direction,-r.dot(across,direction)),r.zero());
    let left=if m.plank {direction} else {horizontal};
    let vertical=if m.plank {g.norm(r.cross(direction,across),r.zero())} else {direction};
    return Frame{at:a,rows:r.axes(left,vertical,r.cross(left,vertical))};
}
fn rotated(q:cloth.Splat,origin:r.Point,basis:r.Matrix)->cloth.Splat {
    let shape=r.multiply(r.multiply(basis,q.covariance),r.transpose(basis));
    return cloth.Splat{..q,position:r.add(origin,r.apply(basis,q.position)),normal:r.apply(basis,q.normal),covariance:shape};
}
pub fn carry(s:solver.Motion,m:Mount,items:List<cloth.Splat>)->Result<Carrier,String> {
    let n=length(s.positions);
    if m.at>=n || m.along>=n || m.across.fold(fn(i)=>i>=n,fn(u)=>m.plank) {return Err("Invalid carry point");}
    let f=frame(m,s.positions);
    let offset=r.scale(r.apply(f.rows,f.at),-1f64);
    return Ok(Carrier{mount:m,local:items.map(fn(q)=>rotated(q,offset,f.rows))});
}
fn staged(q:cloth.Splat)->cloth.Splat {
    let c=q.covariance;
    return cloth.Splat{..q,position:xp.stored(q.position),covariance:r.axes(xp.stored(c.x),xp.stored(c.y),xp.stored(c.z))};
}
pub fn carried(binding:Carrier,s:solver.Motion)->List<cloth.Splat> {
    let f=frame(binding.mount,s.positions);
    let basis=r.transpose(f.rows);
    return binding.local.map(fn(q)=>staged(rotated(q,f.at,basis)));
}

// A late rope shares the host clock. Its update only draws the current
// segment positions, even on the frame on which the strand is added.
record MountedStrand {strand:Strand,sim:solver.Simulation,}
pub fn mount(host:solver.Simulation,o:Spec)->Result<MountedStrand,String> {
    let item=rope(o)?;
    let sim=solver.extend(host,item.net);
    let live=Strand{..item,shared:true,base:length(host.net.points),net:sim.net};
    return Ok(MountedStrand{strand:live,sim:sim});
}
