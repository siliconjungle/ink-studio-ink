module StudioPhysicsRopeTests;
import "../src/physics_rope.ink" as rope;
import "../src/physics_solver.ink" as p;
import "../src/physics_cloth.ink" as cloth;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

// ku-motion and ks-xpbd at ee23e527. Compare the actual Float32 solver
// positions, ramp slots and stage covariances, including changing frames.
fn tail()->rope.Tail {
    let rest=[r.point(0f64,1f64,0f64),r.point(0f64,0.5f64,0f64),r.zero()];
    let spec=rope.Settings{..rope.settings(),stiff:0.4f64,thick:0.03f64,floor:true};
    return rope.trailing(rest,spec).fold(fn(v)=>v,fn(e)=>rope.Tail{sim:p.sim(p.empty(),p.defaults()),time:0f64,rest:[],thick:0f64});
}
fn follow(t:rope.Tail,x:f64,dt:f64,frame:r.Matrix)->rope.Tail {
    return rope.follow(t,dt,r.point(x,1f64,0f64),frame,fn(a,b)=>0.1f64);
}
fn test_trailing_rope_clamps_time_and_turns_rest_targets()->Bool {
    let a=follow(tail(),0.2f64,0.08f64,g.rot(r.point(0f64,0f64,1f64),r.pi()*0.5f64));
    let b=follow(a,0.3f64,0.016f64,r.identity());
    return a.time==0.033f64 && g.dist(a.sim.motion.positions.at_or(2,r.zero()),r.point(1.206552267f64,1.016777158f64,0f64))<1e-6f64 &&
        g.dist(b.sim.motion.positions.at_or(2,r.zero()),r.point(1.001075506f64,0.698457122f64,0f64))<1e-6f64;
}
fn strand(chain:Bool)->rope.Strand {
    let spec=rope.span(r.point(0f64,2f64,0f64),r.point(1f64,2f64,0f64));
    let o=rope.Spec{..spec,n:3,width:0.08f64,chain:chain,bend:0.01f64};
    return rope.rope(o).fold(fn(v)=>v,fn(e)=>rope.Strand{shared:false,spec:spec,net:p.empty(),base:0,segment:0f64,per:0});
}
fn run(s:rope.Strand)->rope.Presentation {
    let sim=p.sim(s.net,p.defaults());
    let drive=p.Drive{..p.idle(),pins:[r.point(0.5f64,2f64,0f64),s.spec.to]};
    return rope.update(s,sim,0.02f64,0.5f64,drive);
}
fn blank()->cloth.Splat {return cloth.Splat{position:r.zero(),normal:r.zero(),covariance:r.identity(),color:0};}
fn test_moving_rope_and_chain_share_geometry_and_draw_distinct_dabs()->Bool {
    let strandA=strand(false);
    let strandB=strand(true);
    let view=run(strandA);
    let sim=view.sim;
    let a=view.dabs;
    let b=rope.draw(strandB,sim);
    let twist=a.at_or(0,blank());
    let ring=b.at_or(0,blank());
    return length(a)==9 && length(b)==30 && twist.color==2 && ring.color==3 &&
        g.dist(rope.at(strandA,sim.motion,1),r.point(0.414450705f64,1.600405216f64,0f64))<1e-6f64 &&
        g.abs(twist.position.x-0.485741794f64)<1e-6f64 && g.abs(twist.covariance.x.y-0.000826438132f64)<1e-8f64 &&
        g.abs(ring.position.y-1.552453876f64)<1e-6f64 && g.abs(ring.covariance.z.z-0.00808254257f64)<1e-8f64;
}

fn moved(m:rope.Mount)->cloth.Splat {
    let item=cloth.Splat{..blank(),position:r.point(0.2f64,0.3f64,0.4f64),covariance:r.diagonal(1f64,2f64,3f64),color:3};
    let start=p.Motion{positions:[r.zero(),r.point(0f64,1f64,0f64),r.point(1f64,0f64,0f64)],velocities:[],broken:[]};
    let end=p.Motion{..start,positions:[r.point(2f64,0f64,0f64),r.point(3f64,0f64,0f64),r.point(2f64,0f64,1f64)]};
    return rope.carry(start,m,[item]).fold(fn(v)=>rope.carried(v,end).at_or(0,blank()),fn(e)=>blank());
}
fn test_carried_plank_and_hanging_frame_rotate_position_and_spread()->Bool {
    let lantern=moved(rope.Mount{at:0,along:1,across:Some(2),plank:false});
    let plank=moved(rope.Mount{at:0,along:2,across:Some(1),plank:true});
    return lantern.position==plank.position && lantern.color==3 &&
        g.dist(lantern.position,r.point(2.3f64,0.4f64,0.2f64))<1e-7f64 &&
        plank.covariance.x.x==2f64 && lantern.covariance.y.y==3f64 && lantern.covariance.z.z==1f64;
}
fn test_shared_rope_uses_own_offset_and_hides_stretched_broken_span()->Bool {
    let spec=rope.Spec{..rope.hanging(r.point(0f64,2f64,0f64),1f64),n:2,pinB:false,slack:1f64,tear:1.1f64,width:0.2f64};
    let local=rope.rope(spec).fold(fn(v)=>v,fn(e)=>strand(false));
    let s=rope.shared(p.Net{..p.empty(),points:[p.point(r.zero(),1f64,0f64)]},local);
    let sim=p.sim(s.net,p.defaults());
    let cut=p.cut(sim,r.point(0f64,1f64,0f64),0.1f64);
    let positions=sim.motion.positions.take(3).concat([r.zero()]);
    let pose=p.resetPose(cut,positions).fold(fn(v)=>v,fn(e)=>sim);
    let view=rope.update(s,pose,0.05f64,0.5f64,p.idle());
    let dabs=view.dabs;
    return view.sim.motion==pose.motion && s.base==1 && rope.at(s,sim.motion,2).y==1f64 && pose.torn==1 && length(dabs)==4 &&
        dabs.at_or(1,blank()).position.y>1.5f64 && dabs.at_or(2,blank()).position.y== -99f64;
}

// ee23e527 ks-xpbd + ku-motion. The first two points already fell
// for 50 ms and lost their link when the sheet and line were registered.
fn rigDrive(t:f64)->p.Drive {
    let sphere=p.Sphere{center:r.point(0.85f64,0.5f64,0f64),radius:0.15f64};
    let pins=[r.point(t,1f64,0f64),r.point(1f64+t,1f64,0f64),r.point(1.3f64-t,1f64,0f64)];
    return p.Drive{..p.idle(),spheres:[sphere],pins:pins};
}
fn moving()->p.Simulation {
    let points=[p.point(r.point(-1f64,2f64,0f64),1f64,0.02f64),p.point(r.point(-1f64,1f64,0f64),1f64,0.02f64)];
    let net=p.Net{..p.empty(),points:points,links:[p.join(points,0,1,0f64,0f64)]};
    let opts=p.Options{..p.defaults(),substeps:2,substepPins:true,fixed:true,damp:0.2f64,gravity:r.point(0f64,-5f64,0f64)};
    return p.step(p.breakLink(p.sim(net,opts),0,0f64),0.05f64,0.05f64,rigDrive(0f64));
}
fn rigTick(q:p.Simulation,t:f64)->Result<p.Simulation,String> {
    return p.stepWith(q,0.05f64,t,2,fn(m,time)=>rigDrive(time),fn(b)=>b.positions);
}
fn loadRig()->Result<Bool,String> {
    let old=moving();
    let o=cloth.Spec{..cloth.defaults(),nu:2,nv:2,at:r.point(0f64,1f64,0f64),u:r.point(1f64,0f64,0f64),v:r.point(0f64,-0.5f64,0f64)};
    let panel=cloth.mount(old,o,cloth.topEdge(o),[]);
    let line=rope.Spec{..rope.hanging(r.point(1.3f64,1f64,0f64),0.6f64),slack:1f64,n:2,pinB:false};
    let sling=rope.mount(panel.sim,line)?;
    let base=panel.sheet.base;
    let stitch=p.connect(sling.sim,base+3,sling.strand.base+2,0.002f64,0f64,[],None)?;
    let load=p.connect(stitch,0,base+2,0.01f64,0f64,[],None)?;
    if base!=2 || panel.sheet.edge!=1 || sling.strand.base!=6 || length(load.net.links)!=11 {return Ok(false);}
    if load.motion.velocities.take(2)!=old.motion.velocities {return Ok(false);}
    return afterLoad(sling.strand,load);
}
fn afterLoad(line:rope.Strand,load:p.Simulation)->Result<Bool,String> {
    let first=rigTick(load,0.1f64)?;
    let resumed=p.restoreMotion(load,first.motion)?;
    let end=rigTick(resumed,0.15f64)?;
    let shown=rope.update(line,end,0.05f64,0.15f64,rigDrive(0.15f64));
    return Ok(end.torn==1 && p.broken(end,0) &&
        first.motion.positions.at_or(5,r.zero())==r.point(1.3306448459625244f64,0.5696067810058594f64,0f64) &&
        end.motion.positions.at_or(0,r.zero()).y==1.927683711051941f64 &&
        end.motion.velocities.at_or(8,r.zero()).y==1.6724109649658203f64 &&
        shown.sim.motion==end.motion && rope.at(line,shown.sim.motion,2).x==1.4677928686141968f64);
}
fn test_attach_moving_cloth_and_rope_then_restore_stitched_contacts()->Bool {
    return loadRig().fold(fn(ok)=>ok,fn(e)=>false);
}
