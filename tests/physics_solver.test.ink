module StudioPhysicsSolverTests;
import "../src/physics_solver.ink" as p;
import "../src/physics_xpbd.ink" as xp;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

fn test_empty()->Bool {return p.sim(p.empty(),p.defaults()).torn==0;}
fn test_fall()->Bool {
    let s=p.sim(p.Net{..p.empty(),points:[p.point(r.zero(),1f64,0f64)]},p.defaults());
    let q=p.step(s,0.3f64,1f64,p.idle());
    return q.motion.positions.at_or(0,r.zero()).y== -0.006295719183981419f64 &&
        q.motion.velocities.at_or(0,r.zero()).y== -0.3228829801082611f64;
}
fn ramp(point:r.Point)->f64 {return point.y-0.22f64*point.x+0.07f64*point.z;}
fn onRamp(s:p.Simulation,d:p.Drive)->p.Simulation {return p.stepField(s,0.5f64,1.6f64,d,fn(point)=>ramp(point));}
fn test_sdf_predicts_normal_and_friction_before_recovering_speed()->Bool {
    let options=p.Options{..p.defaults(),substeps:2,damp:0.7f64,field:true,friction:0.6f64,thick:0.04f64};
    let nodes=[p.point(r.point(0.3f64,0.01f64,0.1f64),1f64,0.03f64),p.point(r.point(0.3f64,1f64,0.1f64),1f64,0.03f64)];
    let s=p.sim(p.Net{..p.empty(),points:nodes},options);
    let force=r.point(2f64,0f64,-1f64);
    let d=p.Drive{..p.idle(),forces:[force,force]};
    let next=onRamp(s,d);
    return next.near==[0] &&
        next.motion.positions.at_or(0,r.zero())==r.point(0.2900680601596832f64,0.12615646421909332f64,0.10297881066799164f64) &&
        next.motion.velocities.at_or(0,r.zero())==r.point(-0.6292498111724854f64,7.130826950073242f64,0.1953953504562378f64) &&
        next.motion.positions.at_or(1,r.zero())==r.point(0.3016602098941803f64,0.9919592142105103f64,0.09916988760232925f64);
}

// ks-xpbd.js @ ee23e527. Four 30 Hz frames with three substeps, two
// moving faces, a gust, a moving pin, variable rest length and two
// sequential sphere contacts. The last projection is a sliding floor.
fn panel()->p.Simulation {
    let points=[p.point(r.point(0f64,0.2f64,0f64),1f64,0.014f64),
        p.point(r.point(0.28f64,0.04f64,0.01f64),1.3f64,0.02f64),
        p.Point{..p.point(r.point(0.43f64,-0.31f64,-0.02f64),1.9f64,0.032f64),drag:3.6f64},
        p.point(r.point(0.25f64,-0.28f64,0.03f64),0.65f64,0.038f64)];
    let links=[p.join(points,0,1,0.00012f64,0f64),p.join(points,1,2,0.00002f64,0f64),
        p.link(2,3,0.18f64,0.00008f64,0f64),p.join(points,3,0,0.002f64,0f64)];
    let net=p.Net{points:points,links:links,pins:[p.pin(0,r.zero())],ties:[p.tie(1,r.zero(),0.0012f64)],
        faces:[p.face(0,1,3,0.93f64),p.face(1,2,3,1.28f64)]};
    return p.sim(net,p.Options{..p.defaults(),gravity:r.point(0f64,-7.3f64,0.04f64),damp:4.1f64,
        substeps:3,fixed:true,substepPins:true,friction:0.37f64});
}
fn lineLengths(links:List<p.Link>,t:f64)->List<f64> {
    return links.map_indexed(fn(i)=>fn(l)=>if i==2 {0.18f64+0.03f64*t} else {l.rest});
}
fn drive(s:p.Simulation,t:f64)->p.Drive {
    let forces=s.net.points.map_indexed(fn(i)=>fn(o)=>r.point(f64_from_u32(i)*0.12f64,-0.26f64*t,0.25f64));
    let spheres=[p.Sphere{center:r.point(0.21f64,-0.18f64,0.09f64),radius:0.145f64},
        p.Sphere{center:r.point(0.39f64,-0.23f64,-0.07f64),radius:0.095f64}];
    let air=p.Wind{base:r.point(0.42f64,0f64,0.19f64),gust:true,strength:0.52f64,turn:0.18f64,freq:0.32f64,scale:0.88f64};
    return p.Drive{pins:[r.point(0.02f64*t,0.2f64-0.01f64*t,0f64)],
        ties:[r.point(0.32f64,0.051f64*t,0.008f64)],lengths:lineLengths(s.net.links,t),forces:forces,spheres:spheres,wind:[air]};
}
fn slide(p0:r.Point,prev:r.Point)->r.Point {
    if p0.y>= -0.34f64 {return p0;}
    return r.point(p0.x+0.74f64*(prev.x-p0.x),-0.34f64,p0.z);
}
fn project(b:p.Batch)->List<r.Point> {
    return b.positions.map_indexed(fn(i)=>fn(q)=>if i==0 {q} else {slide(q,b.previous.at_or(i,q))});
}
fn frame(s:p.Simulation,i:u32)->p.Simulation {
    let out=p.stepWith(s,1f64/30f64,f64_from_u32(i)/30f64,3,fn(m,t)=>drive(s,t),fn(b)=>project(b));
    return out.fold(fn(q)=>q,fn(e)=>s);
}
fn test_gust_faces_drag_actuator_and_moving_anchors()->Bool {
    let first=frame(panel(),1);
    let last=frame(frame(frame(first,2),3),4);
    let x=last.motion.positions;
    let v=last.motion.velocities;
    return first.motion.positions.at_or(3,r.zero())==r.point(0.2708311378955841f64,-0.3400000035762787f64,-0.03657413646578789f64) &&
        first.motion.velocities.at_or(3,r.zero())==r.point(0.10658025741577148f64,0f64,-1.8464328050613403f64) &&
        x.at_or(1,r.zero())==r.point(0.2856189012527466f64,0.0236493069678545f64,0.007234171032905579f64) &&
        x.at_or(2,r.zero())==r.point(0.3989585041999817f64,-0.3377344608306885f64,-0.0018996887374669313f64) &&
        x.at_or(3,r.zero())==r.point(0.2825116813182831f64,-0.2920226454734802f64,-0.13931067287921906f64) &&
        v.at_or(0,r.zero())==r.point(0.019999995827674866f64,-0.010000616312026978f64,0f64) &&
        v.at_or(2,r.zero())==r.point(-0.2205204963684082f64,0.05357176065444946f64,-0.4605737328529358f64);
}
fn x(v:f64)->r.Point {return r.point(v,0f64,0f64);}
fn tether(sub:Bool)->p.Simulation {
    let points=[p.point(x(0f64),1f64,0f64),p.point(x(1f64),1f64,0f64),p.point(x(2f64),1f64,0f64)];
    let links=[p.link(0,1,1f64,0f64,1.4f64),p.Link{..p.link(1,2,0.2f64,0f64,1.2f64),guards:[0]}];
    let net=p.Net{..p.empty(),points:points,links:links,pins:[p.pin(0,x(-1f64)),p.pin(1,x(1f64))]};
    return p.sim(net,p.Options{..p.defaults(),substeps:1,substepPins:sub,gravity:r.zero()});
}
fn test_tear_guards_see_new_breaks_before_the_next_link()->Bool {
    let moving=p.step(tether(true),0.01f64,0.01f64,p.idle());
    let fixed=p.step(tether(false),0.01f64,0.01f64,p.idle());
    return moving.torn==1 && moving.motion.broken==[true,false] &&
        moving.tears==[p.Tear{index:0,ratio:2f64}] && fixed.motion.broken==[false,true] &&
        fixed.tears==[p.Tear{index:1,ratio:5f64}] &&
        p.breakLink(moving,0,19f64)==moving;
}
fn test_cut_tests_endpoints_once_and_preserves_ids_on_append()->Bool {
    let base=tether(true);
    let both=p.sim(p.append(base.net,base.net),p.defaults());
    let shared=p.cut(both,x(0.5f64),0.5f64);
    let cut=p.cut(shared,x(1f64),0.01f64);
    let marked=both.net.links.at_or(3,p.link(0,0,0f64,0f64,0f64));
    return marked.a==4 && marked.b==5 && marked.guards==[2] &&
        shared.torn==0 && cut.torn==4 && p.cut(cut,x(1f64),1f64)==cut;
}
fn failed(q:Result<p.Simulation,String>)->Bool {return q.fold(fn(s)=>false,fn(e)=>true);}
fn test_restore_is_atomic_and_reset_preserves_tears()->Bool {
    let fresh=tether(true);
    let old=p.step(fresh,0.01f64,0.01f64,p.idle());
    let restored=p.restoreMotion(fresh,old.motion).fold(fn(q)=>q,fn(e)=>fresh);
    let reset=p.resetPose(restored,fresh.motion.positions).fold(fn(q)=>q,fn(e)=>fresh);
    let inf=f64_from_bits(9218868437227405312);
    return restored.motion==old.motion && restored.previous==old.motion.positions && restored.torn==1 &&
        reset.motion.velocities==fresh.motion.velocities && reset.motion.broken==[true,false] && reset.age==99 &&
        failed(p.restoreMotion(old,p.Motion{..old.motion,broken:[]})) &&
        failed(p.restoreMotion(old,p.Motion{..old.motion,velocities:[x(0f64),x(inf),x(0f64)]})) &&
        failed(p.resetPose(old,[x(1f64)])) && failed(p.resetPose(old,[x(1f64),x(2f64),x(inf-inf)]));
}
fn invalidCount(s:p.Simulation,seconds:f64)->Bool {
    return failed(p.stepWith(s,seconds,1f64,0,fn(m,t)=>p.idle(),fn(b)=>b.positions));
}
fn test_empty_interval_precedes_substep_validation()->Bool {
    return !invalidCount(panel(),0f64) && invalidCount(panel(),1f64);
}
fn above(s:p.Simulation,height:f64)->p.Simulation {
    return p.stepField(s,0.01f64,1f64,p.idle(),fn(point)=>point.y-height);
}
fn test_sdf_cache_and_reset()->Bool {
    let s=p.sim(p.Net{..p.empty(),points:[p.point(r.zero(),1f64,0f64)]},
        p.Options{..p.defaults(),field:true,gravity:r.zero(),substeps:2});
    var q:p.Simulation=above(s,-1f64);
    for i in 0..6 {q=above(q,0f64);}
    let refreshed=above(q,0f64);
    return q.age==6 && q.motion.positions==[r.zero()] && refreshed.near==[0] &&
        refreshed.motion.positions.at_or(0,r.zero()).y>0.019f64;
}
fn slideContact(up:r.Point)->r.Point {
    return p.contact(x(0.2f64),r.zero(),0.17f64,0.25f64,up,fn(point)=>point.y);
}
fn test_contact_field_fallback_and_tangential_friction()->Bool {
    let up=r.point(0f64,1f64,0f64);
    let q=slideContact(up);
    let zero=p.contactField(r.zero(),0.1f64,0f64,up,fn(point)=>g.len(point)-1f64);
    return g.dist(q,r.point(0.15f64,0.17f64,0f64))<1e-12f64 &&
        zero.fold(fn(h)=>h.normal==up && h.point==up,fn(unit)=>false);
}

// ks-xpbd.js at ee23e527. One moving pin and an actuator constrain a
// falling point against a ramp. projectBatch and project each write into
// the Float32 pose before the one velocity recovery at the end.
fn actuator(time:f64)->p.Drive {
    let pin=r.point(0.1f64+time*0.25f64,0.16f64,0.1f64);
    let force=r.point(0.3f64+time,0.2f64-time,0f64);
    return p.Drive{..p.idle(),pins:[pin],lengths:[0.25f64-0.1f64*time],forces:[force,force]};
}
fn adjusted(batch:p.Batch)->List<r.Point> {
    let q=batch.positions.at_or(1,r.zero());
    let x=xp.single(q.x+0.002f64*batch.time);
    return [batch.positions.at_or(0,r.zero()),r.point(x,q.y,q.z+batch.time*0.001f64)];
}
fn drivenRamp(s:p.Simulation,time:f64)->p.Simulation {
    let moved=p.stepFieldWith(s,0.05f64,time,4,fn(m,t)=>actuator(t),fn(point)=>ramp(point),fn(batch)=>adjusted(batch));
    return moved.fold(fn(q)=>q,fn(e)=>s);
}
fn test_actuator_field_and_projector_share_the_velocity_recovery()->Bool {
    let options=p.Options{..p.defaults(),substeps:4,damp:0.7f64,field:true,substepPins:true,fixed:true};
    let a=r.point(0.1f64,0.16f64,0.1f64);
    let b=r.point(0.3f64,0.01f64,0.1f64);
    let nodes=[p.point(a,1f64,0.03f64),p.point(b,1f64,0.03f64)];
    let net=p.Net{..p.empty(),points:nodes,pins:[p.pin(0,a)],links:[p.join(nodes,0,1,0.0007f64,0f64)]};
    let first=drivenRamp(p.sim(net,options),0.05f64);
    let third=drivenRamp(drivenRamp(first,0.1f64),0.15f64);
    return first.near==[1] && third.age==2 &&
        first.motion.positions.at_or(1,r.zero())==r.point(0.29072946310043335f64,0.30419495701789856f64,0.11443323642015457f64) &&
        third.motion.positions.at_or(1,r.zero())==r.point(0.09343456476926804f64,0.38780131936073303f64,0.11419252306222916f64) &&
        third.motion.velocities.at_or(1,r.zero())==r.point(-2.57277774810791f64,-3.14176082611084f64,-0.19893109798431396f64);
}

fn waterline(v:r.Point)->f64 {return v.y-0.5f64;}
fn test_contact_hit_without_projection_and_invalid_distance()->Bool {
    let up=r.point(0f64,1f64,0f64);
    let q=r.point(0.4f64,0.62f64,0f64);
    let near=p.fieldHit(q,0.1f64,0.03f64,up,waterline);
    let miss=p.projectContact(q,r.zero(),0.1f64,0.03f64,0.25f64,up,waterline);
    let hit=p.projectContact(r.point(0.4f64,0.4f64,0f64),r.zero(),0.1f64,0.03f64,0.25f64,up,waterline);
    let bad=p.fieldHit(q,0.1f64,0.03f64,up,fn(v)=>f64_from_bits(18442240474082181120));
    return near.fold(fn(v)=>v.fold(fn(h)=>h.point.y==0.5f64,fn(u)=>false),fn(e)=>false) &&
        miss.fold(fn(v)=>v==None,fn(e)=>false) && bad.fold(fn(v)=>false,fn(e)=>true) &&
        hit.fold(fn(v)=>v.fold(fn(x)=>g.dist(x,r.point(0.3f64,0.6f64,0f64))<1e-12f64,fn(u)=>false),fn(e)=>false);
}
fn blowing(s:p.Simulation)->p.Simulation {
    return p.stepWind(s,0.02f64,0.5f64,p.idle(),fn(v,t)=>r.point(v.x+t,0f64,0f64));
}
fn test_spatial_wind_resamples_point_position_and_substep_time()->Bool {
    let node=p.Point{..p.point(r.point(1f64,0f64,0f64),1f64,0f64),drag:3f64};
    let options=p.Options{..p.defaults(),gravity:r.zero(),damp:0f64,substeps:2};
    let s=p.sim(p.Net{..p.empty(),points:[node]},options);
    let q=blowing(s);
    return q.motion.positions.at_or(0,r.zero()).x==1.0013307332992554f64;
}
fn test_flow_adapter_clears_unwritten_components()->Bool {
    let wind=p.fromFlow(r.point(1f64,2f64,3f64),4f64,fn(a,b,c,t,out)=>r.point(out.x,out.y,a+b+c+t));
    return wind==r.point(0f64,0f64,10f64);
}

// ks-xpbd.js @ ee23e527. A guarded triangle under wind, a moving
// anchor, a compliant tie, a sphere and a floor. Both projections edit
// the same node. A batch edit to a pin must survive point projection.
fn drivenTriangle()->p.Simulation {
    let a=p.point(r.point(0f64,0.25f64,0f64),1f64,0.03f64);
    let b=p.Point{..p.point(r.point(0.5f64,0.14f64,0f64),2f64,0.05f64),drag:0.8f64};
    let c=p.point(r.zero(),1f64,0.02f64);
    let guard=p.Link{..p.join([a,b,c],1,2,0.002f64,0f64),guards:[0]};
    let net=p.Net{points:[a,b,c],pins:[p.pin(0,a.rest)],faces:[p.face(0,1,2,0.8f64)],
        links:[p.link(0,1,0.2f64,0.003f64,1.2f64),guard],ties:[p.tie(2,c.rest,0.001f64)]};
    return p.sim(net,p.Options{..p.defaults(),fixed:true,substepPins:true,field:true,damp:0.25f64,
        substeps:2,gravity:r.point(0f64,-1f64,0f64),friction:0.25f64,thick:0.01f64});
}
fn triangleDrive(t:f64)->p.Drive {
    let sphere=p.Sphere{center:r.point(0.5f64,0.12f64,0f64),radius:0.1f64};
    return p.Drive{..p.idle(),spheres:[sphere],pins:[r.point(t,0.25f64,0f64)],lengths:[0.2f64+t],
        ties:[r.point(0.05f64*t,0.01f64,0f64)],forces:[r.zero(),r.point(0f64,0f64,t),r.point(0f64,0f64,2f64*t)]};
}
fn shift(rows:List<r.Point>,i:u32,dx:f64)->List<r.Point> {
    return buffer(rows).set(i,r.add(rows.at_or(i,r.zero()),r.point(dx,0f64,0f64))).freeze();
}
fn batchEdit(b:p.Batch,events:List<p.Tear>)->p.Projection {
    let expected:u32=if b.time==0.05f64 {1} else {0};
    if length(events)!=expected {return p.unchanged(b);}
    return p.Projection{positions:shift(shift(b.positions,1,0.02f64),0,0.001f64),previous:shift(b.previous,1,-0.01f64)};
}
fn pointEdit(q:p.ContactSite)->Option<r.Point> {
    if q.index==2 {return None;}
    return Some(r.add(q.position,r.point(q.radius*q.time,0f64,0f64)));
}
fn triangleTick(s:p.Simulation,t:p.Tick)->p.Simulation {
    let hit=p.windMove(s,triangleDrive(t.time),t.step,t.time,fn(v,u)=>r.point(u+v.x,1f64,2f64+v.y));
    return p.projectWith(hit,t,fn(v)=>v.y,fn(b,events)=>batchEdit(b,events),fn(q)=>pointEdit(q));
}
fn triangleStep(s:p.Simulation,t:f64)->p.Simulation {
    let next=p.stepPipeline(s,0.1f64,t,2,[],fn(v)=>v.y,fn(q,tick)=>triangleTick(q,tick));
    return next.fold(fn(q)=>q,fn(e)=>s);
}
fn test_spatial_wind_sphere_field_batch_and_mobile_projection_share_one_recovery()->Bool {
    let q=triangleStep(drivenTriangle(),0.1f64);
    let x=q.motion.positions;
    let v=q.motion.velocities;
    return q.motion.broken==[true,false] && length(q.tears)==1 && x.at_or(0,r.zero()).x==0.10100000351667404f64 &&
        x.at_or(1,r.zero())==r.point(0.5933424830436707f64,0.353738009929657f64,0.06427585333585739f64) &&
        x.at_or(2,r.zero()).y==0.029999999329447746f64 && v.at_or(1,r.zero()).x==1.4751338958740234f64;
}
fn test_pipeline_resume_keeps_the_tear_without_a_second_callback()->Bool {
    let start=drivenTriangle();
    let first=triangleStep(start,0.1f64);
    let resumed=p.restoreMotion(start,first.motion).fold(fn(q)=>q,fn(e)=>start);
    let q=triangleStep(resumed,0.2f64);
    let event=first.tears.at_or(0,p.Tear{index:0,ratio:0f64});
    return event.index==0 && g.abs(event.ratio-1.8577645528992095f64)<1e-12f64 &&
        q.torn==1 && length(q.tears)==0 && q.motion==triangleStep(first,0.2f64).motion &&
        q.motion.positions.at_or(1,r.zero())==r.point(0.8271237015724182f64,0.5440244078636169f64,0.1423657089471817f64) &&
        q.motion.velocities.at_or(2,r.zero()).z==0.0016517291078343987f64;
}

fn launched()->p.Simulation {
    let points=[r.zero(),r.point(1f64,0f64,0f64),r.point(0f64,1f64,0f64)];
    let o=p.Options{..p.defaults(),gravity:r.point(0f64,-1f64,0f64),fixed:true,damp:0f64,substeps:1};
    let net=p.Net{..p.empty(),points:points.map(fn(x)=>p.point(x,1f64,0.03f64))};
    return p.step(p.sim(net,o),0.1f64,0.1f64,p.idle());
}
fn lateBind()->Result<Bool,String> {
    let s=launched();
    let airy=p.drag(s,1,1.5f64)?;
    let panel=p.attach(airy,[p.pin(0,r.zero())],[p.tie(2,r.zero(),0.01f64)],[p.face(0,1,2,1f64)])?;
    let d=p.Drive{..p.idle(),pins:[r.point(0f64,0.2f64,0f64)],ties:[r.point(0f64,1f64,0.2f64)]};
    let after=blown(panel,d);
    return Ok(panel.motion==s.motion && panel.previous==s.previous &&
        after.motion.positions.at_or(1,r.zero())==r.point(1f64,-0.028493542224168777f64,0.019355831667780876f64) &&
        after.motion.positions.at_or(2,r.zero())==r.point(0f64,0.9850038290023804f64,0.10079754889011383f64) &&
        after.motion.velocities.at_or(0,r.zero())==r.zero() &&
        after.motion.velocities.at_or(2,r.zero()).z==1.007975459098816f64 &&
        p.attach(panel,[],[],[p.face(3,1,2,1f64)]).fold(fn(q)=>false,fn(e)=>true));
}
fn test_live_drag_pin_tie_and_face_keep_falling_velocity_until_next_step()->Bool {
    return lateBind().fold(fn(q)=>q,fn(e)=>false);
}
fn blown(panel:p.Simulation,d:p.Drive)->p.Simulation {
    return p.stepWind(panel,0.1f64,0.2f64,d,fn(x,t)=>r.point(0f64,0f64,1f64+t));
}
