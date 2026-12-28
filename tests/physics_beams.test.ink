module StudioPhysicsBeamsTests;
import "../src/physics_colliders.ink" as h;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

fn arch()->h.Bend {
    return h.Bend{half:r.point(2f64,0.5f64,0.5f64),axis:0,offsets:[r.zero(),r.point(0f64,1f64,0f64),r.zero()],
        position:r.point(0f64,2f64,0f64),rotation:r.identity()};
}
fn close(x:f64,y:f64)->Bool {return g.abs(x-y)<1e-8f64;}
fn test_bent_spans_keep_identity_and_slope_in_world_queries()->Bool {
    let q=h.beam("beam","oak",arch()).fold(fn(v)=>v,fn(e)=>h.nothing());
    let a=h.columns(q,-1f64,0f64,-4f64,8f64);
    let b=h.ray(q,r.point(1f64,6f64,0f64),r.point(0f64,-1f64,0f64),5f64);
    return a.map(fn(v)=>v.part==0 && v.material=="oak" && v.id=="beam" && close(v.ray.point.y,3f64) &&
        close(v.ray.normal.x,-0.4472135955f64))==[true] &&
        b.map(fn(v)=>v.part==1 && close(v.ray.t,3f64) && close(v.ray.normal.x,0.4472135955f64) &&
        close(v.ray.normal.y,0.894427191f64))==[true];
}
fn test_center_joint_is_interior_and_fast_clearance_uses_rest_shape()->Bool {
    let q=h.beam("beam","oak",arch()).fold(fn(v)=>v,fn(e)=>h.nothing());
    let above=r.point(-1f64,3.5f64,0f64);
    return close(h.distance(q,r.point(0f64,3f64,0f64),false),-0.5f64) &&
        close(h.distance(q,above,true),0.5f64) && close(h.distance(q,above,false),0.4472135955f64);
}

fn test_rotating_arm_distinguishes_upright_sweep_from_tilt()->Bool {
    let arm=h.geometry([h.box(r.point(2f64,0.1f64,0.1f64))],r.point(0f64,2f64,0f64),r.identity());
    let stop=[h.box(r.point(0.15f64,0.15f64,0.15f64))];
    let wall=h.geometry(stop,r.point(0f64,2f64,1.5f64),r.identity());
    let high=h.geometry(stop,r.point(0f64,3.5f64,0f64),r.identity());
    let angle=1.5707963267948966f64;
    let yaw=h.sweepYaw(arm,wall,r.zero(),angle);
    let tilt=h.sweepRotation(arm,high,r.zero(),g.rot(r.point(0f64,0f64,1f64),angle));
    return yaw.hit && !yaw.limited && close(yaw.time,0.882642384686f64) && close(yaw.normal.x,0.983056541f64) &&
        !h.sweepYaw(arm,high,r.zero(),angle).hit && tilt.hit && !tilt.limited &&
        close(tilt.time,0.882642384546f64) && close(tilt.normal.x,-0.983056541f64);
}

fn test_local_limits_allow_round_point_but_require_flat_span()->Bool {
    let origin=r.zero();
    let tip=r.point(1f64,0f64,0f64);
    let sphere=h.localCapsule(origin,origin,0.5f64,false);
    let box=h.localBox(r.point(1f64,0.005f64,0.5f64),tip,0f64);
    let thin=h.localBox(r.point(1f64,0.004f64,0.5f64),tip,0f64);
    let bad=h.localCapsule(origin,origin,0.5f64,true);
    return h.local([sphere,box]).fold(fn(v)=>v.half==r.point(2f64,0.5f64,0.5f64),fn(e)=>false) &&
        h.local([box,thin]).fold(fn(v)=>false,fn(e)=>true) && h.local([bad]).fold(fn(v)=>false,fn(e)=>true) &&
        h.local(buffer_fill(12,sphere).freeze()).fold(fn(v)=>length(v.parts)==12,fn(e)=>false) &&
        h.local(buffer_fill(13,sphere).freeze()).fold(fn(v)=>false,fn(e)=>true);
}
