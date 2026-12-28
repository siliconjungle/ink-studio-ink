module Studio.SceneCameraStaging;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "portlens_frames.ink" as frames;
import "portlens_core.ink" as core;
import "portlens_motion.ink" as motion;
import "portlens_scalar.ink" as optics;

record Orbit {yaw:Option<core.Pair>,pitch:Option<core.Pair>,distance:Option<core.Pair>,}
pub fn unrestricted()->Orbit {return Orbit{yaw:None,pitch:None,distance:None};}
pub fn orbit(o:Orbit,minimum:f64)->Result<Orbit,String> {
    if !o.yaw.fold(fn(q)=>core.interval(q.x,q.y,-1e6f64,1e6f64)&&q.y-q.x<=r.tau(),fn(u)=>true) {
        return Err("yaw needs an increasing interval of at most one revolution");
    }
    if !o.pitch.fold(fn(q)=>core.interval(q.x,q.y,-r.pi()/2f64,r.pi()/2f64),fn(u)=>true) {
        return Err("pitch must be within ±π/2");
    }
    if !o.distance.fold(fn(q)=>q.x>0f64&&q.x>=minimum&&q.x<=q.y&&is_finite(q.y),fn(u)=>true) {
        return Err("distance needs an increasing positive interval");
    }
    return Ok(o);
}
fn yawBound(yaw:f64,q:core.Pair)->f64 {
    if q.y-q.x>=r.tau() {return yaw;}
    let middle=(q.x+q.y)/2f64;
    return core.wrap(yaw,middle+motion.angle(yaw-middle),q.x,q.y);
}
pub fn constrain(v:frames.View,o:Orbit)->frames.View {
    let yaw=o.yaw.fold(fn(q)=>yawBound(v.yaw,q),fn(u)=>v.yaw);
    let pitch=o.pitch.fold(fn(q)=>core.bound(v.pitch,q.x,q.y),fn(u)=>v.pitch);
    let dist=o.distance.fold(fn(q)=>core.bound(v.dist,q.x,q.y),fn(u)=>v.dist);
    return frames.View{..v,yaw:yaw,pitch:pitch,dist:dist};
}

record Optics {sensor:Option<f64>,focal:Option<f64>,fov:Option<f64>,focus:Option<f64>,}
record Lens {sensorHeight:f64,focalLength:f64,fov:f64,focusDistance:Option<f64>,}
pub fn empty()->Optics {return Optics{sensor:None,focal:None,fov:None,focus:None};}
pub fn settings(v:frames.View)->Optics {
    return Optics{sensor:Some(v.sensorHeight),focal:None,fov:Some(v.fov),focus:Some(v.focusDistance)};
}
fn scalar(v:Option<f64>,base:f64)->f64 {return v.fold(fn(x)=>x,fn(u)=>base);}
fn positive(x:f64)->Bool {return is_finite(x)&&x>0f64;}
pub fn lens(base:Optics,change:Optics)->Result<Lens,String> {
    let old=scalar(base.sensor,24f64);
    let sensor=scalar(change.sensor,old);
    if !positive(sensor) {return Err("sensor height must be positive millimeters");}
    if !change.focal.fold(fn(v)=>positive(v),fn(u)=>true) {return Err("invalid focal length");}
    let before=scalar(base.fov,base.focal.fold(fn(mm)=>optics.angle(mm,old),fn(u)=>38f64*r.pi()/180f64));
    let mm=scalar(change.focal,optics.millimeters(before,old));
    let angle=optics.angle(mm,sensor);
    if change.focal!=None&&!(g.abs(scalar(change.fov,angle)-angle)<1e-10f64) {return Err("choose field of view or focal length");}
    let fov=if change.focal!=None||(change.sensor!=None&&change.fov==None) {angle} else {scalar(change.fov,before)};
    let focus=if change.focus!=None {change.focus} else {base.focus};
    if !motion.validAngle(fov)||!positive(optics.millimeters(fov,sensor)) {return Err("invalid vertical field of view");}
    if !focus.fold(fn(v)=>positive(v),fn(u)=>true) {return Err("focus distance must be positive");}
    return Ok(Lens{sensorHeight:sensor,focalLength:optics.millimeters(fov,sensor),fov:fov,focusDistance:focus});
}
pub fn composition(p:core.Pair)->Result<core.Pair,String> {
    if !core.normalized(p.x)||!core.normalized(p.y) {return Err("composition is a normalized screen point [u,v]");}
    return Ok(p);
}
pub fn apply(v:frames.View,change:Optics,aim:Option<core.Pair>)->Result<frames.View,String> {
    let result=lens(settings(v),change)?;
    let center=composition(aim.fold(fn(q)=>q,fn(u)=>core.Pair{x:v.cx,y:v.cy}))?;
    return Ok(frames.View{..v,sensorHeight:result.sensorHeight,fov:result.fov,
        focusDistance:scalar(result.focusDistance,v.dist),cx:center.x,cy:center.y});
}
pub fn valid(v:frames.View)->Bool {
    return positive(v.dist)&&is_finite(v.yaw)&&is_finite(v.pitch)&&is_finite(v.target.x)&&is_finite(v.target.y)&&is_finite(v.target.z);
}
pub fn blend(a:frames.View,b:frames.View,weight:f64)->Result<frames.View,String> {
    if !core.normalized(weight) {return Err("blend weight must be in [0,1]");}
    if !valid(a)||!valid(b) {return Err("invalid camera pose");}
    let first=apply(a,empty(),None)?;
    let last=apply(b,empty(),None)?;
    if weight==0f64 {return Ok(first);}
    if weight==1f64 {return Ok(last);}
    let mixed=frames.blend(first,last,weight);
    return Ok(frames.View{..mixed,incoming:choose(weight>=0.5f64,b.incoming,a.incoming)});
}

// An absent focus remains absent through distance edits. Only materialise
// the distance fallback when exporting the dense camera used by the rig.
record Layer {
    target:Option<r.Point>,dist:Option<f64>,yaw:Option<f64>,pitch:Option<f64>,
    optics:Optics,composition:Option<core.Pair>,projection:String,ortho:Option<Bool>,
}
pub fn layer()->Layer {
    return Layer{target:None,dist:None,yaw:None,pitch:None,optics:empty(),composition:None,projection:"",ortho:None};
}
record View {camera:frames.View,lens:Lens,}
fn resolve(v:View,q:Layer,l:Lens)->View {
    let prev=v.camera;
    let at=q.target.fold(fn(p)=>p,fn(u)=>prev.target);
    let aim=q.composition.fold(fn(p)=>p,fn(u)=>core.Pair{x:prev.cx,y:prev.cy});
    let ortho=q.ortho.fold(fn(b)=>b,fn(u)=>if q.projection=="" {prev.incoming} else {q.projection=="orthographic"});
    let dist=scalar(q.dist,prev.dist);
    let out=frames.View{target:at,dist:dist,yaw:scalar(q.yaw,prev.yaw),pitch:scalar(q.pitch,prev.pitch),
        fov:l.fov,sensorHeight:l.sensorHeight,focusDistance:scalar(l.focusDistance,dist),cx:aim.x,cy:aim.y,incoming:ortho};
    return View{camera:out,lens:l};
}
fn overlay(v:View,q:Layer)->Result<View,String> {
    let base=Optics{..settings(v.camera),focus:v.lens.focusDistance};
    let l=lens(base,q.optics)?;
    return Ok(resolve(v,q,l));
}
pub fn view(base:Layer,layers:List<Layer>)->Result<View,String> {
    let l=lens(base.optics,empty())?;
    let defaults=frames.View{target:r.zero(),dist:12f64,yaw:0f64,pitch:0f64,fov:l.fov,
        sensorHeight:l.sensorHeight,focusDistance:12f64,cx:0.5f64,cy:0.5f64,incoming:false};
    var out:View=resolve(View{camera:defaults,lens:l},base,l);
    var issue:String="";
    for row in layers {
        if issue=="" {
            let next=overlay(out,row);
            issue=next.fold(fn(v)=>"",fn(e)=>e);
            let prior=out;
            out=next.fold(fn(v)=>v,fn(e)=>prior);
        }
    }
    if issue!="" {return Err(issue);}
    if !valid(out.camera)||!core.normalized(out.camera.cx)||!core.normalized(out.camera.cy) {return Err("invalid camera pose or composition");}
    return Ok(out);
}
