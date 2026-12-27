module Studio.RigStrokeTests;
import "../src/rig_stroke.ink" as stroke;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;

fn test_pectoral_retains_subharmonic_after_a_full_body_stroke()->Bool {
    let a=137.42f64*r.tau();
    let b=stroke.wrap(a,25);
    return b<25f64*r.tau() && m.abs(r.sin(a)-r.sin(b))<1e-9f64 &&
        m.abs(r.sin(0.68f64*a+1f64)-r.sin(0.68f64*b+1f64))<1e-9f64 &&
        stroke.wrap(-0.5f64*r.tau(),1)==r.pi() && stroke.wrap(a,0)==a;
}
fn test_round_to_nearest_spine_parent_before_local_hinge()->Bool {
    let a=r.Transform{axes:r.identity(),offset:r.zero()};
    let b=r.Transform{axes:r.rotate_y(r.pi()/2f64),offset:r.point(2f64,1f64,0f64)};
    let p=r.point(1f64,0f64,0f64);
    let fin=stroke.hinge([a,b],0.5f64,p,r.point(0f64,0f64,r.pi()/2f64));
    return m.dist(r.place(fin,p),r.point(2f64,1f64,-1f64))<1e-9f64 &&
        m.dist(r.place(fin,r.scale(p,2f64)),r.point(2f64,2f64,-1f64))<1e-9f64 &&
        stroke.nearest([a,b],0.499f64).offset.x==0f64 &&
        stroke.nearest([a,b],2f64).offset.x==2f64 && stroke.nearest([],0f64).axes.x.x==1f64;
}
fn test_oblique_lid_compresses_before_the_look_rotation()->Bool {
    let pin=r.point(-0.1f64,-0.151f64,0.163f64);
    let axes=r.rotate_z(r.pi()/4f64);
    let eye=stroke.orientedScale(pin,axes,r.point(1f64,0f64,1f64),r.point(0f64,r.pi()/2f64,0f64));
    let p=r.add(pin,r.point(0f64,1f64,0f64));
    return m.dist(r.place(eye,pin),pin)<1e-9f64 &&
        m.dist(r.place(eye,p),r.add(pin,r.point(0f64,0.5f64,-0.5f64)))<1e-9f64;
}
