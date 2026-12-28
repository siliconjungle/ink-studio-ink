module StudioPhysicsReview;
import "physics_cloth.ink" as cloth;
import "physics_solver.ink" as solver;
import "physics_xpbd.ink" as xp;
import "geometry_math.ink" as g;
import "rig.ink" as r;

// phf-cloth-review.js. Review runs a separate, untearable proxy of a panel.
// Sampling and baking never modify the live cloth or the captured pose.
record Header {nu:u32,nv:u32,fps:u32,regions:List<String>,sourceTime:f64,}
record Clip {header:Header,frames:List<List<r.Point>>,duration:f64,}
record Policy {fps:u32,maxSeconds:f64,minimum:f64,quietFor:f64,speed:f64,}
pub fn defaults()->Policy {
    return Policy{fps:60,maxSeconds:8f64,minimum:0.6f64,quietFor:0.45f64,speed:0.04f64};
}
fn shape(h:Header,count:u32)->Bool {
    if h.nu<2 || h.nu>96 || h.nv<2 || h.nv>96 || h.fps<30 || h.fps>120 {return false;}
    if count<1 || count>quot_or(8000000,h.nu*h.nv*3,0) || !is_finite(h.sourceTime) || h.sourceTime<0f64 {return false;}
    return length(h.regions)==h.nu*h.nv && foldl(h.regions,true,fn(v)=>fn(ok)=>ok && (v=="pin" || v=="free" || v=="protected"));
}
fn storePose(pose:List<r.Point>)->List<r.Point> {return pose.map(fn(p)=>xp.stored(p));}
fn take(h:Header,frames:List<List<r.Point>>)->Clip {
    let seconds=f64_from_u32(length(frames)-1)/f64_from_u32(h.fps);
    return Clip{header:h,frames:frames,duration:seconds};
}
pub fn clip(h:Header,frames:List<List<r.Point>>)->Result<Clip,String> {
    if !shape(h,length(frames)) {return Err("Invalid cloth bake or sample budget");}
    let poses=frames.map(fn(frame)=>storePose(frame));
    if !foldl(poses,true,fn(x)=>fn(ok)=>ok && solver.valid(x,h.nu*h.nv)) {return Err("Invalid cloth bake frame");}
    return Ok(take(h,poses));
}
fn interpolate(frames:List<List<r.Point>>,fps:u32,time:f64)->Result<List<r.Point>,String> {
    if !is_finite(time) || length(frames)==0 {return Err("Invalid cloth sample");}
    let frame=r.max(0f64,r.min(time*f64_from_u32(fps),f64_from_u32(length(frames)-1)));
    let i=g.unsigned(floor(frame));
    let f=frame-floor(frame);
    let a=frames.at_or(i,[]);
    if f<=1e-9f64 {return Ok(a);}
    let b=frames.at_or(i+1,a);
    return Ok(a.map_indexed(fn(j)=>fn(p)=>xp.stored(g.lerp(p,b.at_or(j,p),f))));
}
pub fn sample(c:Clip,time:f64)->Result<List<r.Point>,String> {
    return interpolate(c.frames,c.header.fps,time);
}
record Review {
    spheres:List<solver.Sphere>,panel:cloth.Sheet,policy:Policy,header:Header,phase:String,sim:solver.Simulation,
    frames:List<List<r.Point>>,quiet:f64,maxSpeed:f64,tick:u32,
}
record State {phase:String,time:f64,quiet:f64,maxSpeed:f64,frames:u32,}
pub fn state(q:Review)->State {
    let rate=f64_from_u32(q.header.fps);
    return State{phase:q.phase,time:f64_from_u32(q.tick)/rate,quiet:q.quiet/rate,maxSpeed:q.maxSpeed,frames:length(q.frames)};
}
fn idle(panel:cloth.Sheet,policy:Policy,h:Header)->Review {
    return Review{spheres:[],panel:panel,policy:policy,header:h,phase:"idle",sim:solver.sim(solver.empty(),solver.defaults()),
        frames:[],quiet:0f64,maxSpeed:0f64,tick:0};
}
fn budget(p:Policy)->u32 {return g.unsigned(floor(p.maxSeconds*f64_from_u32(p.fps)));}
pub fn create(panel:cloth.Sheet,p:Policy,regions:Option<List<String>>)->Result<Review,String> {
    if !(p.maxSeconds>=1f64 && p.maxSeconds<=30f64 && p.minimum>=0f64 && p.quietFor>0f64 &&
        p.minimum+p.quietFor<=p.maxSeconds && p.speed>0f64 && is_finite(p.speed)) {return Err("Invalid settle policy");}
    let width=panel.spec.nu;
    let roles=regions.fold(fn(v)=>v,fn(u)=>panel.grid.points.map_indexed(fn(i)=>fn(v)=>if i<width {"pin"} else {"free"}));
    let h=Header{nu:width,nv:panel.spec.nv,fps:p.fps,regions:roles,sourceTime:0f64};
    if !shape(h,budget(p)+1) {return Err("Invalid panel or region mask");}
    return Ok(idle(panel,p,h));
}
pub fn discard(q:Review)->Review {return idle(q.panel,q.policy,Header{..q.header,sourceTime:0f64});}
pub fn setRegions(q:Review,regions:List<String>)->Result<Review,String> {
    if regions==q.header.regions {return Ok(q);}
    return create(q.panel,q.policy,Some(regions));
}
pub fn start(q:Review,pose:List<r.Point>,time:f64,o:solver.Options)->Result<Review,String> {
    let h=Header{..q.header,sourceTime:time};
    let before=storePose(pose);
    if !shape(h,1) || !solver.valid(before,h.nu*h.nv) || !solver.valid([o.gravity],1) ||
        !is_finite(o.damp) || o.damp<0f64 || o.substeps<1 || o.substeps>32 {return Err("Invalid cloth preview");}
    let ids=cloth.index(length(before)).filter(fn(i)=>h.regions.at_or(i,"")!="free");
    let proxy=cloth.proxy(q.panel,ids);
    let sim=solver.resetPose(solver.sim(proxy.net,o),before)?;
    return Ok(Review{..idle(q.panel,q.policy,h),phase:"running",frames:[before],sim:sim});
}
fn speed(a:List<r.Point>,b:List<r.Point>,fps:f64)->f64 {
    let distances=a.map_indexed(fn(i)=>fn(p)=>g.dist(p,b.at_or(i,p))*fps);
    return foldl(distances,0f64,fn(d)=>fn(best)=>r.max(best,d));
}
fn recordFrame(q:Review,next:solver.Simulation)->Review {
    let x=next.motion.positions;
    if !solver.valid(x,q.header.nu*q.header.nv) {return Review{..q,phase:"failed"};}
    let tick=q.tick+1;
    let fps=f64_from_u32(q.header.fps);
    let peak=speed(x,q.sim.motion.positions,fps);
    let p=q.policy;
    let progress=xp.review_step(f64_from_u32(tick),fps,p.minimum,peak,p.speed,q.quiet,p.quietFor,f64_from_u32(budget(p)));
    let phase=if progress.settled {"settled"} else {if progress.expired {"unsettled"} else {"running"}};
    return Review{..q,tick:tick,quiet:progress.quiet,phase:phase,sim:next,maxSpeed:peak,frames:q.frames.concat([x])};
}
fn nextFrame(q:Review,targets:List<r.Point>,d:solver.Drive)->Review {
    let fps=f64_from_u32(q.header.fps);
    let t=f64_from_u32(q.tick+1)/fps;
    if !solver.valid(targets,length(q.sim.net.pins)) {return Review{..q,phase:"failed"};}
    let sim=solver.step(q.sim,1f64/fps,t,solver.Drive{..d,pins:targets,spheres:q.spheres.concat(d.spheres)});
    return recordFrame(q,sim);
}
pub fn startEnvironment(q:Review,pose:List<r.Point>,time:f64,o:solver.Options,spheres:List<solver.Sphere>)->Result<Review,String> {
    if !foldl(spheres,true,fn(v)=>fn(ok)=>ok && is_finite(v.radius) && v.radius>=0f64 && solver.valid([v.center],1)) {
        return Err("Invalid cloth collider");
    }
    let next=start(q,pose,time,o)?;
    return Ok(Review{..next,spheres:spheres});
}
fn targetFrame(q:Review,before:List<r.Point>,t:f64,pinAt:fn(u32,r.Point,f64)->r.Point)->List<r.Point> {
    let roles=q.header.regions;
    return q.sim.net.pins.map(fn(p)=>if roles.at_or(p.index,"")=="pin" {
        pinAt(p.index,before.at_or(p.index,p.at),t)
    } else {before.at_or(p.index,p.at)});
}
fn until(q:Review,time:f64)->u32 {
    return g.unsigned(floor(r.min(time,q.policy.maxSeconds)*f64_from_u32(q.header.fps)+1e-8f64));
}
pub fn advance(q:Review,time:f64,d:solver.Drive,pinAt:fn(u32,r.Point,f64)->r.Point)->Result<Review,String> {
    if q.phase=="idle" || time<0f64 || !is_finite(time) {return Err("Invalid preview time or state");}
    let fps=f64_from_u32(q.header.fps);
    let end=g.unsigned(floor(r.min(time,q.policy.maxSeconds)*fps+1e-8f64));
    let before=q.frames.at_or(0,[]);
    let roles=q.header.regions;
    var run:Review=q;
    while run.phase=="running" && run.tick<end limit 3600 {
        let t=f64_from_u32(run.tick+1)/fps;
        let targets=run.sim.net.pins.map(fn(p)=>if roles.at_or(p.index,"")=="pin" {
            pinAt(p.index,before.at_or(p.index,p.at),t)
        } else {before.at_or(p.index,p.at)});
        run=nextFrame(run,targets,d);
    }
    return Ok(run);
}
fn elapsed(q:Review)->f64 {return f64_from_u32(q.tick+1)/f64_from_u32(q.header.fps);}
// Pass a named stepEnvironment driver so the same scene callbacks can be
// used in live presentation and review without retaining host closures.
pub fn advanceEnvironment(q:Review,time:f64,pinAt:fn(u32,r.Point,f64)->r.Point,
    simulate:fn(solver.Simulation,f64,f64,solver.Drive)->solver.Simulation)->Result<Review,String> {
    if q.phase=="idle" || time<0f64 || !is_finite(time) {return Err("Invalid preview time or state");}
    let end=until(q,time);
    var run:Review=q;
    while run.phase=="running" && run.tick<end limit 3600 {
        let targets=targetFrame(run,q.frames.at_or(0,[]),elapsed(run),pinAt);
        let d=solver.Drive{..solver.idle(),pins:targets,spheres:q.spheres};
        if !solver.valid(targets,length(run.sim.net.pins)) {run=Review{..run,phase:"failed"};}
        else {run=recordFrame(run,simulate(run.sim,1f64/f64_from_u32(q.header.fps),elapsed(run),d));}
    }
    return Ok(run);
}
pub fn preview(q:Review,time:f64,before:Bool)->Result<List<r.Point>,String> {
    if q.phase=="idle" || !is_finite(time) {return Err("Start preview before sampling");}
    if before {return Ok(q.frames.at_or(0,[]));}
    return interpolate(q.frames,q.header.fps,time);
}
record Baked {review:Review,clip:Clip,}
pub fn bake(q:Review)->Result<Baked,String> {
    if q.phase!="settled" && q.phase!="baked" {return Err("Cloth must settle before it can be baked");}
    return Ok(Baked{review:Review{..q,phase:"baked"},clip:take(q.header,q.frames)});
}
