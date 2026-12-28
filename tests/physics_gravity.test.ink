module StudioPhysicsGravityTests;
import "../src/physics_contacts.ink" as c;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

fn x(v:f64)->r.Point {return r.point(v,0f64,0f64);}
fn sphere(span:f64)->c.Surface {
    return c.gravityRay(fn(p)=>g.len(p)-1f64,r.point(2f64,0.6f64,0f64),x(-1f64),span);
}
fn test_ray_refines_curved_hit_and_respects_reach()->Bool {
    let q=sphere(1.3f64);
    let expected=r.point(0.8000063060236101f64,0.5999915918764678f64,0f64);
    return !sphere(1f64).hit && q.hit && g.dist(q.point,expected)<1e-9f64 && g.dist(q.normal,expected)<1e-9f64;
}
fn test_ray_rejects_backfaces_and_deep_starts()->Bool {
    let q=c.gravityRay(fn(p)=>p.x,x(-0.003f64),x(-1f64),0f64);
    let deep=c.gravityRay(fn(p)=>p.x,x(-0.003001f64),x(-1f64),1f64);
    let away=c.gravityRay(fn(p)=>p.x,x(0f64),x(1f64),1f64);
    let skin=c.gravityRay(fn(p)=>p.x,x(0.00002f64),x(-1f64),0f64);
    return q.hit && q.point==r.zero() && skin.hit && !deep.hit && !away.hit;
}
fn test_rotating_frame_and_optional_up()->Bool {
    let spin=r.point(0f64,0f64,1f64);
    let q=c.normalize(x(-4f64),spin,None,1f64).fold(fn(v)=>v,fn(e)=>c.frame(r.zero()));
    let bad=c.normalize(x(-4f64),spin,Some(r.zero()),1f64);
    let v=c.advance(q.acceleration,q.angularVelocity,r.point(0f64,1f64,0f64),0.1f64,r.zero());
    return bad.fold(fn(a)=>false,fn(e)=>true) && g.dist(q.up,x(1f64))<1e-12f64 && g.dist(v,r.point(-0.19734398477318713f64,1.019800444000254f64,0f64))<1e-9f64;
}
fn test_rotating_field_discards_axial_offset_and_can_disable_coriolis()->Bool {
    let f=c.Field{..c.uniform(r.zero()),kind:"rotation",omega:2f64};
    let p=r.point(2f64,0f64,1f64);
    let q=c.sampleField(f,p);
    let quiet=c.sampleField(c.Field{..f,coriolis:false},p);
    return c.validField(f) && !c.validField(c.Field{..f,axis:r.zero()}) && q.acceleration.x==8f64 &&
        q.acceleration.z==0f64 && q.up.x== -1f64 && q.angularVelocity.z== -2f64 && quiet.angularVelocity==r.zero();
}
