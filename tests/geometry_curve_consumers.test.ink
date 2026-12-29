module Studio.GeometryCurveConsumers;
import "../src/geometry_families.ink" as f;
import "../src/geometry_adaptive.ink" as a;
import "../src/geometry_path.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/geometry_sweep.ink" as w;
import "../src/portscene_services.ink" as sec;
import "../src/scene_camera_track.ink" as c;
import "../src/portlens_frames.ink" as frames;
import "../src/animation_timing.ink" as anim;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

// ee23e527 curve-analysis and curve-families. Supply the sampled rail to
// the camera once. Reconstruct its world eye from the returned orbit.
fn camera(path:p.Path,target:v.Point,t:f64)->Result<v.Point,String> {
    let base=c.shot("follow");
    let pose=frames.View{..base.pose,target:target};
    let shot=c.Shot{..base,pose:pose,rail:Some(path.rail),progress:[anim.key(0f64,[t])]};
    let rig=c.compile(c.Definition{shots:[shot],sequence:[]})?;
    let sample=c.sample(rig,0f64,"")?;
    let view=sample.camera;
    let dir=v.point(js.sin(view.yaw)*js.cos(view.pitch),js.sin(view.pitch),js.cos(view.yaw)*js.cos(view.pitch));
    return Ok(m.mad(view.target,dir,view.dist));
}
fn invalid()->v.Point {return v.point(js.nan(),js.nan(),js.nan());}
fn test_interpolated_camera()->Bool {
    let points=[v.point(0f64,0f64,3f64),v.point(3f64,2f64,0f64),v.point(0f64,4f64,-3f64),v.point(-3f64,2f64,0f64)];
    let budget=a.Budget{..a.defaults(),tolerance:0.002f64};
    let options=a.Settings{..a.interpolation(),path:p.Options{..p.defaults(),closed:Some(true)},adaptive:Some(budget)};
    let path=a.interpolate(points,options).map(fn(value)=>value.curve.path);
    let expected=path.fold(fn(value)=>p.at(value,value.rail.distance*0.37f64),fn(err)=>Err(err))
        .fold(fn(sample)=>sample.p,fn(err)=>invalid());
    let eye=path.fold(fn(value)=>camera(value,v.point(0f64,2f64,0f64),0.37f64),fn(err)=>Err(err))
        .fold(fn(pos)=>pos,fn(err)=>invalid());
    let pinned=v.point(1.9976553742343435f64,3.1659096432035003f64,-1.7488644648052507f64);
    return m.dist(eye,expected)<=1e-9f64 && m.dist(expected,pinned)<=1e-9f64 &&
        path.fold(fn(value)=>length(value.rail.points)==129 && m.abs(value.rail.distance-19.693032110268742f64)<1e-10f64,fn(err)=>false);
}
fn test_superellipse_sweep()->Bool {
    let ellipse=f.Ellipse{x:1.4f64,y:1f64,exponent:3f64,phase:0f64};
    let options=f.Options{..f.defaults(),segments:Some(64)};
    let curve=f.create(f.Recipe{family:f.Family.Superellipse(ellipse),options:options});
    let points=curve.fold(fn(value)=>value.route.path.rail.points,fn(err)=>[]);
    let section=sec.SweepProfile{..w.defaults(),shape:"round",w:0.08f64,h:0.08f64};
    let solid=w.path(points,p.defaults().up,section,0f64);
    let distance=solid.fold(fn(s)=>w.distance(s,points.at_or(0,invalid())),fn(err)=>js.nan());
    let tenth=solid.fold(fn(s)=>w.distance(s,points.at_or(10,invalid())),fn(err)=>js.nan());
    let eye=curve.fold(fn(value)=>camera(value.route.path,v.zero(),0.25f64),fn(err)=>Err(err));
    return distance<0f64 && is_finite(tenth) && m.abs(distance+0.07599999830126762f64)<1e-12f64 &&
        m.abs(tenth-distance)<1e-12f64 && length(points)==65 && f.superellipse(ellipse,options)==Ok(points) &&
        eye.fold(fn(pos)=>m.dist(pos,v.point(0f64,0f64,-1f64))<1e-7f64,fn(err)=>false);
}
