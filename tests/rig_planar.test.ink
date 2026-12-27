module Studio.RigPlanarTests;
import "../src/rig_planar.ink" as align;
import "../src/rig.ink" as r;
import "../src/rig_deform.ink" as rig;
import "../src/geometry_math.ink" as m;

fn test_fixed_middle_moves_both_ends_from_corrected_neighbours()->Bool {
    let p=r.point(1f64,0f64,0f64);
    let q=r.point(2f64,0f64,0f64);
    let v=align.fixedLinks([r.point(1f64,2f64,0f64),q,r.zero(),r.scale(q,-1f64)],2,1f64);
    return m.dist(v.at_or(0,p),r.point(1f64,1f64,0f64))<1e-9f64 &&
        m.dist(v.at_or(1,q),p)<1e-9f64 && m.dist(v.at_or(3,p),r.scale(p,-1f64))<1e-9f64;
}
fn test_pose_fits_an_off_axis_root_and_matches_mean_height()->Bool {
    let a=r.point(0f64,0f64,-1f64);
    let b=r.point(0f64,0f64,1f64);
    let q=align.fit([a,b],[r.point(2f64,0f64,4f64),r.point(4f64,2f64,4f64)]);
    let tip=align.apply(q,b);
    return m.abs(q.yaw-r.pi()*0.5f64)<1e-9f64 && m.dist(tip,r.point(4f64,1f64,4f64))<1e-9f64;
}
// SlateTurtles.make: p7 #182, wet dive during a power stroke.
fn test_banked_carapace_pins_the_shell_joint()->Bool {
    let pin=r.point(0f64,0.237336f64,-0.096162f64);
    let at=r.point(0.019762542063f64,0.274419830630f64,-0.096162f64);
    let turn=r.point(0.224334803368f64,0.060183694530f64,-0.081730943189f64);
    let q=align.upright(rig.sizedAt(pin,at,turn,r.point(1f64,1f64,1f64)),pin);
    return m.dist(align.apply(q,pin),at)<1e-9f64 && m.abs(q.yaw-0.069394946825f64)<1e-9f64;
}
fn test_collapsed_spine_and_missing_rows()->Bool {
    let p=r.point(3f64,2f64,1f64);
    let q=align.fit([p,p],[r.zero(),r.zero()]);
    let back=align.fixedLinks([p,p],0,0.5f64);
    return q.yaw==0f64 && m.dist(align.apply(q,p),r.zero())<1e-9f64 &&
        back.at_or(1,p).y==2.5f64 && m.dist(align.fit([p],[]).offset,r.zero())==0f64;
}
