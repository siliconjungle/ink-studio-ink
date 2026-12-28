module StudioPhysicsBladesTests;
import "../src/physics_blades.ink" as blades;
import "../src/physics_cloth.ink" as cloth;
import "../src/physics_solver.ink" as solver;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;

// ku-motion.blades, seed 17. The second blade has a shorter inclined root.
fn roots()->List<blades.Root> {
    return [blades.root(r.zero()),blades.Root{position:r.point(2f64,0f64,0f64),normal:r.point(1f64,1f64,0f64),scale:0.8f64}];
}
fn options()->blades.Spec {
    return blades.Spec{..blades.defaults(),segments:3,per:2,seed:17f64,buoyancy:0.75f64,stiff:0.003f64};
}
fn flow(p:r.Point,t:f64)->r.Point {return r.point(1f64+0.5f64*p.y,0f64,t);}
fn blank()->cloth.Splat {return cloth.Splat{position:r.zero(),normal:r.zero(),color:0,covariance:r.identity()};}
fn step(f:blades.Field,s:solver.Simulation)->solver.Simulation {
    return solver.stepWind(s,blades.interval(f,0.02f64),0.25f64,solver.idle(),flow);
}
fn sample()->Result<Bool,String> {
    let f=blades.blades(options(),roots())?;
    let s=solver.sim(f.net,blades.options(f.spec));
    let after=step(f,s);
    let dabs=blades.draw(f,after.motion);
    let first=dabs.at_or(0,blank());
    let last=dabs.at_or(11,blank());
    return Ok(length(dabs)==12 && first.color==1 && last.color==2 &&
        g.dist(s.motion.positions.at_or(3,r.zero()),r.point(-0.0624812804f64,0.87575823f64,0.0194189958f64))<1e-7f64 &&
        g.dist(after.motion.positions.at_or(7,r.zero()),r.point(2.528401852f64,0.553187311f64,-0.0024321254f64))<1e-6f64 &&
        g.abs(first.position.x+0.0025573347f64)<1e-7f64 && g.abs(first.covariance.x.z+0.0008393321f64)<1e-8f64 &&
        g.abs(last.position.y-0.506572962f64)<1e-6f64 && g.abs(last.covariance.y.y-0.00472541153f64)<1e-8f64);
}
fn test_seeded_reeds_in_spatial_current_match_pose_and_covariance()->Bool {
    return sample().fold(fn(v)=>v,fn(e)=>false);
}
fn shared()->Result<Bool,String> {
    let field=blades.bladesWith(options(),roots(),fn(t)=>0.1f64+t*0.05f64)?;
    let prefix=solver.Net{..solver.empty(),points:[solver.point(r.zero(),1f64,0.05f64)]};
    let linked=blades.shared(prefix,field);
    let sim=solver.sim(linked.net,blades.options(field.spec));
    let q=blades.update(linked,sim,0.05f64,0.25f64,solver.idle());
    let base=solver.sim(field.net,blades.options(field.spec));
    return Ok(q==sim && blades.draw(linked,q.motion)==blades.draw(field,base.motion) &&
        length(q.net.links)==10 && length(q.net.ties)==6 && q.net.points.at_or(4,solver.none()).radius==0.07500000298023224f64);
}
fn test_custom_width_and_shared_owner_keep_root_offsets_without_double_step()->Bool {
    return shared().fold(fn(v)=>v,fn(e)=>false);
}
