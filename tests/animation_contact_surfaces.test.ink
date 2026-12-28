module StudioAnimationContactSurfacesTests;
import "../src/animation_contact_surfaces.ink" as s;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;
fn up()->r.Point {return r.point(0f64,1f64,0f64);}
fn down()->r.Point {return r.scale(up(),-1f64);}
fn target()->r.Point {return r.point(1f64,2f64,0f64);}
fn facing()->r.Point {return r.point(0f64,0f64,1f64);}
fn rig()->List<s.Link> {
    return [s.link(4,r.zero()),s.link(0,up()),s.link(1,r.scale(up(),2f64)),s.link(2,r.scale(up(),3f64))];
}
fn request()->s.Request {
    let chain=s.Chain{upper:1,lower:2,pole:Some(r.point(1f64,0f64,0f64))};
    return s.Request{part:3,tip:s.rigid(r.point(0.25f64,3f64,0f64)),local:up(),weight:1f64,chain:Some(chain)};
}
fn near(p:r.Point,q:r.Point)->Bool {return m.dist(p,q)<1e-8f64;}
fn test_foot_and_pin()->Bool {
    let q=request();
    let foot=s.seat(rig(),q,target(),facing(),1f64);
    let free=s.Request{..q,part:0,chain:None};
    let pinned=s.seat(rig(),free,target(),facing(),1f64);
    return near(s.position(foot,q),target())&&near(s.normalAt(foot,q),facing())&&
        near(s.joint(foot,2),r.point(0.9994997998398398f64,1.0316251501201203f64,0f64))&&
        near(s.position(pinned,free),target())&&near(s.normalAt(pinned,free),facing())&&near(s.joint(pinned,2),r.point(0.75f64,2f64,-1f64));
}
fn test_lower_twist()->Bool {
    let q=s.Request{..request(),part:2};
    let pose=s.seat(rig(),q,target(),facing(),1f64);
    return near(s.position(pose,q),target())&&near(s.normalAt(pose,q),r.point(0.0004458375931016635f64,0.9701423977010158f64,0.242535625036333f64));
}
fn test_support_budget()->Bool {
    let h=[s.Helper{part:0,limit:0.2f64,weight:1f64}];
    let goal=r.point(4f64,1f64,0f64);
    let a=s.assist(rig(),request(),h,goal,1f64,[],fn(i)=>false);
    let b=s.assist(a.rig,request(),h,goal,1f64,a.spent,fn(i)=>false);
    let blocked=s.assist(rig(),request(),h,goal,1f64,[],fn(i)=>i==0);
    return length(a.turns)==1&&m.abs(a.turns.at_or(0,s.Turn{part:0,degrees:0f64}).degrees-11.459155902616464f64)<1e-9f64&&
        near(s.joint(a.rig,1),r.point(0.19866933079506122f64,0.9800665778412416f64,0f64))&&length(b.turns)==0&&blocked.rig==rig();
}
fn floorHit(origin:r.Point,axis:r.Point,d:f64)->Option<s.Hit> {
    return Some(s.Hit{point:m.mad(origin,axis,d),normal:r.scale(down(),3f64),distance:d,surface:Some("wood"),owner:Some("step")});
}
fn capture()->Result<Bool,String> {
    let c=s.project(up(),r.scale(down(),2f64),1f64,"sole",fn(o,a,d)=>floorHit(o,a,d))?;
    let miss=s.project(up(),down(),1f64,"",fn(o,a,d)=>None)?;
    return Ok(c.direction==down()&&c.hit.fold(fn(h)=>h.point==r.zero()&&h.normal==up()&&h.owner==Some("step"),fn(unit)=>false)&&miss.hit==None&&
        s.project(up(),down(),1f64,"",fn(o,a,d)=>floorHit(o,a,d+0.001f64))==Err("Invalid surface intersection"));
}
fn test_world_ray()->Bool {return capture()==Ok(true)&&!s.direction(r.zero())&&s.direction(down());}
fn test_deformed_normal()->Bool {
    let tip=s.mapped(up(),fn(p)=>r.point(p.x,p.y+p.x,p.z));
    let q=s.Request{..request(),tip:tip};
    return near(s.normalAt(rig(),q),m.unit(r.point(-1f64,1f64,0f64)));
}
