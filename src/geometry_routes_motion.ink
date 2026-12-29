module Studio.GeometryRoutesMotion;
import "geometry_routes.ink" as g;
import "geometry_math.ink" as m;
import "js_math.ink" as js;
import "js_number.ink" as number;
import "rig.ink" as v;

// p9f-route-follower. Use distances on the original arc, including the
// asymmetric look window, without moving the center through the turn.
record Options {loop:Bool,lookAhead:f64,up:v.Point,}
record Track {length:f64,loop:Bool,look:f64,up:v.Point,}
record Follower {track:Track,route:g.Route,}
record Pose {distance:f64,t:f64,lap:f64,point:v.Point,forward:v.Point,side:v.Point,up:v.Point,ended:Bool,}
pub fn defaults()->Options {return Options{loop:false,lookAhead:0.8f64,up:v.point(0f64,1f64,0f64)};}
fn unit(p:v.Point)->Bool {return g.finite(p) && is_finite(m.len(p)) && m.len(p)>1e-8f64;}
fn invalid()->String {return "A route follower needs a sampled route, positive look ahead and a nonzero up direction";}
pub fn sampledFollower(total:f64,at:fn(f64)->g.Frame,o:Options)->Result<Track,String> {
    if !is_finite(total) || total<=1e-7f64 || !is_finite(o.lookAhead) || o.lookAhead<=0f64 || !unit(o.up) {
        return Err(invalid());
    }
    let first=at(0f64).point;
    let last=at(1f64).point;
    if !g.finite(first) || !g.finite(last) {return Err("Route samples need finite points");}
    if o.loop && m.dist(first,last)>1e-5f64 {return Err("A repeating route needs coincident endpoints");}
    return Ok(Track{length:total,loop:o.loop,look:v.min(o.lookAhead,total*0.24f64),up:m.unit(o.up)});
}
pub fn follower(route:g.Route,o:Options)->Result<Follower,String> {
    if route.error!=0 || length(route.sections)==0 {return Err(invalid());}
    let track=sampledFollower(route.length,fn(t)=>g.sample(route,t),o)?;
    return Ok(Follower{track:track,route:route});
}
fn along(track:Track,d:f64)->f64 {
    let total=track.length;
    return if track.loop {number.remainder(number.remainder(d,total)+total,total)} else {m.clamp(d,0f64,total)};
}
fn aim(center:g.Frame,ahead:v.Point,behind:v.Point,direction:f64)->Result<v.Point,String> {
    if !g.finite(center.point)|| !g.finite(ahead)|| !g.finite(behind) {return Err("Route samples need finite points");}
    let heading=v.sub(ahead,behind);
    if unit(heading) {return Ok(m.unit(heading));}
    if !unit(center.tangent) {return Err("Route sample needs a direction at this distance");}
    return Ok(m.unit(v.scale(center.tangent,direction)));
}
pub fn sampleOn(track:Track,at:fn(f64)->g.Frame,distance:f64,direction:f64)->Result<Pose,String> {
    if !is_finite(distance) || (direction!=1f64 && direction!= -1f64) {
        return Err("Route poses need a finite distance and direction of 1 or -1");
    }
    let d=along(track,distance);
    let t=d/track.length;
    let center=at(t);
    let ahead=at(along(track,d+track.look*0.74f64*direction)/track.length).point;
    let behind=at(along(track,d-track.look*0.26f64*direction)/track.length).point;
    let forward=aim(center,ahead,behind,direction)?;
    let side=g.cross_axis(forward,track.up);
    let lap=if track.loop {floor(distance/track.length)} else {0f64};
    let ended= !track.loop && (if direction==1f64 {distance>=track.length} else {distance<=0f64});
    return Ok(Pose{distance:d,t:t,lap:lap,point:center.point,forward:forward,side:side,up:v.cross(forward,side),ended:ended});
}
pub fn sample(f:Follower,distance:f64,direction:f64)->Result<Pose,String> {
    return sampleOn(f.track,fn(t)=>g.sample(f.route,t),distance,direction);
}

// p9g-upright-route-motion. Use the largest horizontal baseline for
// yaw, then test all three axes of every pin against one transform.
record Baseline {index:u32,run:f64,}
fn baseline(points:List<v.Point>,a:v.Point)->Baseline {
    var best:Baseline=Baseline{index:0,run:0f64};
    var i:u32=0;
    for p in points {
        let run=js.hypot(p.x-a.x,p.z-a.z);
        if run>best.run {best=Baseline{index:i,run:run};}
        i=i+1;
    }
    return best;
}
fn yaw(a:v.Point,b:v.Point,run:f64,tolerance:f64)->Option<v.Matrix> {
    if run<=tolerance {return Some(v.identity());}
    let size=js.hypot(b.x,b.z);
    if size==0f64 || m.abs(size-run)>tolerance {return None;}
    let ax=a.x/run;
    let az=a.z/run;
    let cos=(ax*b.x+az*b.z)/size;
    let sin=(az*b.x-ax*b.z)/size;
    return Some(v.Matrix{x:v.point(cos,0f64,sin),y:v.point(0f64,1f64,0f64),z:v.point(-sin,0f64,cos)});
}
fn verify(before:List<v.Point>,after:List<v.Point>,move:v.Transform,tolerance:f64)->Bool {
    var ok:Bool=true;
    var i:u32=0;
    for p in before {
        ok=ok && m.dist(v.place(move,p),after.at_or(i,v.zero()))<=tolerance;
        i=i+1;
    }
    return ok;
}
pub fn uprightMotion(before:List<v.Point>,after:List<v.Point>,tolerance:f64)->Result<Option<v.Transform>,String> {
    if length(before)==0 || length(before)!=length(after) || !is_finite(tolerance) || tolerance<=0f64 ||
        !foldl(before,true,fn(p)=>fn(ok)=>ok && g.finite(p)) || !foldl(after,true,fn(p)=>fn(ok)=>ok && g.finite(p)) {
        return Err("Upright motion needs paired 3D points and a positive tolerance");
    }
    let a=before.at_or(0,v.zero());
    let b=after.at_or(0,v.zero());
    let far=baseline(before,a);
    let axis=yaw(v.sub(before.at_or(far.index,a),a),v.sub(after.at_or(far.index,b),b),far.run,tolerance);
    if axis==None {return Ok(None);}
    let move=v.pivot(axis.fold(fn(row)=>row,fn(unit)=>v.identity()),a,b);
    return Ok(if verify(before,after,move,tolerance) {Some(move)} else {None});
}
