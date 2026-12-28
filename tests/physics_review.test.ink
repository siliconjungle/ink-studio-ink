module StudioPhysicsReviewTests;
import "../src/physics_review.ink" as review;
import "../src/physics_solver.ink" as solver;
import "../src/physics_cloth.ink" as cloth;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

fn header()->review.Header {
    return review.Header{nu:2,nv:2,fps:30,regions:["pin","pin","protected","free"],sourceTime:7f64};
}
fn panel()->cloth.Sheet {
    let o=cloth.Spec{..cloth.defaults(),nu:2,nv:2,at:r.point(0f64,1f64,0f64),u:r.point(1f64,0f64,0f64),v:r.point(0f64,-1f64,0f64)};
    return cloth.cloth(o,[],[]);
}
fn start()->review.Review {
    let p=review.Policy{..review.defaults(),fps:30,maxSeconds:1f64,minimum:0f64,quietFor:0.1f64};
    let s=panel();
    let q=review.create(s,p,Some(header().regions)).fold(fn(v)=>v,fn(e)=>review.idle(s,p,header()));
    let o=solver.Options{..solver.defaults(),gravity:r.zero()};
    return review.start(q,cloth.restPose(s),7f64,o).fold(fn(v)=>v,fn(e)=>q);
}
fn run(q:review.Review,t:f64)->review.Review {
    return review.advance(q,t,solver.idle(),fn(i,p,time)=>r.point(p.x,p.y,r.min(time,0.1f64))).fold(fn(v)=>v,fn(e)=>q);
}
fn test_moving_pins_protected_point_and_free_corner_settle_before_bake()->Bool {
    let q=run(start(),1f64/30f64);
    let mid=review.preview(q,1f64/60f64,false).fold(fn(v)=>v,fn(e)=>[]);
    let rest=review.preview(q,1f64,true).fold(fn(v)=>v,fn(e)=>[]);
    let done=run(q,1f64);
    let state=review.state(done);
    return q.phase=="running" && g.abs(q.maxSpeed-1.000000052154f64)<1e-7f64 &&
        mid.at_or(0,r.zero()).z==0.01666666753590107f64 && mid.at_or(2,r.zero())==r.zero() &&
        g.abs(mid.at_or(3,r.zero()).y-0.000277546438f64)<1e-8f64 && rest==cloth.restPose(q.panel) &&
        review.bake(q).fold(fn(v)=>false,fn(e)=>true) && state.phase=="settled" && state.frames==7 &&
        state.time==0.2f64 && state.quiet==0.1f64 &&
        review.bake(done).fold(fn(v)=>v.review.phase=="baked" && v.clip.duration==0.2f64 && v.clip.header==header(),fn(e)=>false);
}
fn test_relabel_discards_only_changed_runs_and_clip_samples_clamp()->Bool {
    let q=start();
    let a=cloth.restPose(q.panel);
    let b=a.map(fn(p)=>r.point(p.x,p.y,2f64));
    let loaded=review.clip(header(),[a,b]);
    let mid=loaded.fold(fn(c)=>review.sample(c,1f64/60f64).fold(fn(v)=>v,fn(e)=>[]),fn(e)=>[]);
    return mid.at_or(3,r.zero()).z==1f64 && loaded.fold(fn(c)=>review.sample(c,9f64).fold(fn(v)=>v==b,fn(e)=>false),fn(e)=>false) &&
        review.clip(header(),[a,b.drop(1)]).fold(fn(c)=>false,fn(e)=>true) &&
        review.setRegions(q,header().regions).fold(fn(v)=>v.phase=="running",fn(e)=>false) &&
        review.setRegions(q,["pin","pin","free","free"]).fold(fn(v)=>v.phase=="idle",fn(e)=>false) &&
        review.setRegions(q,["pin"]).fold(fn(v)=>false,fn(e)=>true);
}

fn test_unsettled_preview_cannot_bake_and_discard_releases_frames()->Bool {
    let q=start();
    let drift=review.advance(q,2f64,solver.idle(),fn(i,p,t)=>r.point(p.x,p.y,t)).fold(fn(v)=>v,fn(e)=>q);
    let idle=review.discard(drift);
    return drift.phase=="unsettled" && drift.tick==30 && review.bake(drift).fold(fn(v)=>false,fn(e)=>true) &&
        idle.phase=="idle" && length(idle.frames)==0 && review.preview(idle,0f64,false).fold(fn(v)=>false,fn(e)=>true);
}
