module Studio.DeformPathTests;
import "../src/animation_spine.ink" as spine;
import "../src/animation_noodle.ink" as noodle;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;

// tests/rebirth-deform-reference.mjs samples the same four authored
// idle stations. KIT.spine uses 24 subdivisions and stops at L-1e-6.
fn test_idle_crest_spacing_and_endpoint()->Bool {
    let stations=[r.point(-0.107f64,2.044f64,0f64),r.point(-0.468f64,2.353f64,-0.158f64),
        r.point(-0.389f64,2.674f64,-0.154f64),r.point(0.126f64,2.681f64,0.059f64)];
    let path=spine.line(spine.dense(stations),25);
    return length(path.c)==26 && length(path.arc)==73 &&
        m.dist(path.c.at_or(12,r.zero()),r.point(-0.4839009027150981f64,2.5290025068950324f64,-0.17913478898795307f64))<1e-12f64 &&
        m.dist(path.c.at_or(25,r.zero()),r.point(0.12599907627539533f64,2.6809999987108157f64,0.058999616944922346f64))<1e-12f64;
}
fn loopPoints()->List<r.Point> {
    var circle:Buffer<r.Point>=Buffer.empty();
    for i in 0..33 {
        let t=r.tau()*f64_from_u32(i)/32f64;
        circle=circle.push(r.point(0.203f64*m.sin(t),0f64,-0.203f64*m.cos(t)));
    }
    return circle.freeze();
}
fn test_hawser_eye_off_axis_and_seam()->Bool {
    let axis=noodle.axis(r.zero(),r.point(0f64,1.248f64,0f64),r.zero(),false);
    let line=noodle.build(axis,loopPoints(),128);
    let q=noodle.locate(axis,r.zero(),r.point(0f64,0.213f64,0f64),line.lengths,line.span);
    let first=noodle.Knot{c:r.zero(),right:r.zero(),back:r.zero()};
    let a=line.knots.at_or(q.index,first);
    let b=line.knots.at_or(q.index+1,first);
    let ring=noodle.section(a,b,q.f);
    let right=noodle.onSection(ring,1f64,0f64,q.end);
    let back=noodle.onSection(ring,0f64,1f64,q.end);
    return length(line.knots)==129 && m.dist(line.knots.at_or(0,first).c,line.knots.at_or(128,first).c)<1e-12f64 &&
        m.dist(ring.c,r.point(0.17828084638483818f64,0f64,-0.09700247512499349f64))<1e-12f64 &&
        m.dist(right,r.point(0.24839959769203293f64,-0.996809065761695f64,-0.13514755515396407f64))<1e-12f64 &&
        m.dist(back,r.point(-0.6973440738546763f64,-0.07984699366414501f64,0.37934346708333655f64))<1e-12f64;
}
