module Studio.GeometryRoutesMotionTests;
import "../src/geometry_routes.ink" as g;
import "../src/geometry_routes_motion.ink" as f;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn xyz(x:f64,y:f64,z:f64)->v.Point {return v.point(x,y,z);}
fn up()->v.Point {return xyz(0f64,1f64,0f64);}
fn track()->g.Route {return g.polyline([v.zero(),xyz(4f64,0f64,0f64),xyz(4f64,0f64,2f64)],up());}
fn at(path:Result<f.Follower,String>,d:f64,dir:f64)->Result<f.Pose,String> {
    return path.fold(fn(value)=>f.sample(value,d,dir),fn(err)=>Err(err));
}
fn test_turn()->Bool {
    let follow=f.follower(track(),f.Options{..f.defaults(),lookAhead:1f64});
    let total=follow.fold(fn(x)=>x.track.length,fn(err)=>0f64);
    let bend=at(follow,3.9f64,1f64);
    let end=at(follow,12f64,1f64);
    let start=at(follow,0f64,-1f64);
    return total==6f64 && at(follow,2.5f64,1f64).map(fn(x)=>x.point)==Ok(xyz(2.5f64,0f64,0f64)) &&
        bend.fold(fn(x)=>m.dist(x.forward,xyz(0.49026123963255946f64,0f64,0.8715755371245489f64))<1e-10f64 &&
            m.dist(x.point,xyz(3.9f64,0f64,0f64))<1e-12f64 && m.dist(x.up,up())<1e-12f64,fn(err)=>false) &&
        end.fold(fn(x)=>x.point==xyz(4f64,0f64,2f64) && x.forward==xyz(0f64,0f64,1f64) && x.ended,fn(err)=>false) &&
        start.fold(fn(x)=>x.forward==xyz(-1f64,0f64,0f64) && x.ended,fn(err)=>false);
}
fn test_closed_laps()->Bool {
    let path=g.polyline([v.zero(),xyz(2f64,0f64,0f64),xyz(2f64,1f64,2f64),v.zero()],up());
    let follow=f.follower(path,f.Options{..f.defaults(),loop:true});
    let a=at(follow,0f64,1f64);
    let b=at(follow,path.length,1f64);
    let lap=b.fold(fn(x)=>x.lap,fn(err)=>0f64);
    let left=at(follow,-1e-5f64,1f64);
    let right=at(follow,1e-5f64,1f64);
    return lap==1f64 && b.map(fn(x)=>x.ended)==Ok(false) && at(follow,-0.1f64,1f64).map(fn(x)=>x.lap)==Ok(-1f64) &&
        a.map(fn(x)=>x.point)==b.map(fn(x)=>x.point) && a.map(fn(x)=>x.forward)==b.map(fn(x)=>x.forward) &&
        left.fold(fn(before)=>right.fold(fn(after)=>m.dist(before.forward,after.forward)<0.001f64,fn(err)=>false),fn(err)=>false);
}
fn test_vertical_and_invalid()->Bool {
    let lift=g.polyline([v.zero(),up()],up());
    let baseline=f.defaults();
    let follow=f.follower(lift,baseline);
    return f.follower(track(),f.Options{..baseline,loop:true})==Err("A repeating route needs coincident endpoints") &&
        f.follower(track(),f.Options{..baseline,up:v.zero()}).fold(fn(ok)=>false,fn(err)=>true) &&
        f.follower(track(),f.Options{..baseline,lookAhead:0f64}).fold(fn(ok)=>false,fn(err)=>true) &&
        follow.fold(fn(x)=>f.sample(x,0.4f64,1f64).fold(fn(q)=>q.forward==up() && q.side==xyz(0f64,0f64,1f64) &&
            q.up==xyz(1f64,0f64,0f64),fn(err)=>false),fn(err)=>false) &&
        at(follow,0f64,0f64).fold(fn(ok)=>false,fn(err)=>true) && at(follow,js.nan(),1f64).fold(fn(ok)=>false,fn(err)=>true);
}
fn test_tangent_fallback()->Bool {
    let frame=g.sample(track(),0f64);
    let settings=f.sampledFollower(5f64,fn(t)=>frame,f.defaults());
    let bad=g.Frame{..frame,tangent:v.zero()};
    let reverse=settings.fold(fn(x)=>f.sampleOn(x,fn(t)=>frame,1f64,-1f64),fn(err)=>Err(err));
    let stopped=settings.fold(fn(x)=>f.sampleOn(x,fn(t)=>bad,1f64,1f64),fn(err)=>Err(err));
    return reverse.map(fn(x)=>m.dist(x.forward,xyz(-1f64,0f64,0f64)))==Ok(0f64) &&
        stopped==Err("Route sample needs a direction at this distance");
}
fn test_upright()->Bool {
    let guide=[v.zero(),up(),xyz(2f64,1f64,0f64),xyz(2f64,2f64,2f64)];
    let moved=guide.map(fn(p)=>xyz(p.z+3f64,p.y-0.4f64,1f64-p.x));
    let turn=f.uprightMotion(guide,moved,1e-5f64).fold(fn(x)=>x,fn(err)=>None);
    let translation=turn.map(fn(x)=>x.offset);
    let shear=moved.map(fn(p)=>xyz(p.x,p.y+p.x*0.2f64,p.z));
    let stretch=moved.map(fn(p)=>xyz(p.x*1.1f64,p.y,p.z));
    return translation==Some(xyz(3f64,-0.4f64,1f64)) &&
        turn.fold(fn(x)=>m.dist(x.axes.x,xyz(0f64,0f64,1f64))<1e-9f64 && x.axes.y==up() &&
            m.dist(x.axes.z,xyz(-1f64,0f64,0f64))<1e-9f64,fn(err)=>false) &&
        f.uprightMotion(guide,shear,1e-5f64)==Ok(None) && f.uprightMotion(guide,stretch,1e-5f64)==Ok(None);
}
fn test_translation_and_rejection()->Bool {
    let a=[xyz(1f64,2f64,3f64),xyz(1f64,4f64,3f64)];
    let b=[xyz(2f64,3f64,4f64),xyz(2f64,5f64,4f64)];
    let shift=v.Transform{axes:v.identity(),offset:xyz(1f64,1f64,1f64)};
    return f.uprightMotion(a,b,1e-5f64)==Ok(Some(shift)) &&
        f.uprightMotion([v.zero(),up()],[xyz(1f64,0f64,1f64),xyz(1f64,2f64,1f64)],1e-5f64)==Ok(None) &&
        f.uprightMotion([],[],1e-5f64).fold(fn(ok)=>false,fn(err)=>true) &&
        f.uprightMotion(a,b,0f64).fold(fn(ok)=>false,fn(err)=>true);
}
