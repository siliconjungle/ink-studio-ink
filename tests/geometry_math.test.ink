module Studio.GeometryMathTest;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as js;

// V.perp and V.norm from kit/k0-math.js ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// The threshold applies to the supplied Y, before normalization.
fn test_perp_axis_switch()->Bool {
    let below=g.perp(r.point(1f64,0.899999f64,2f64));
    let edge=g.perp(r.point(1f64,0.9f64,2f64));
    let neg=g.perp(r.point(1f64,-0.9f64,2f64));
    return g.dist(below,r.point(0.8944271909999159f64,0f64,-0.4472135954999579f64))<1e-14f64 &&
        g.dist(edge,r.point(0f64,-0.9119215051751063f64,0.41036467732879783f64))<1e-14f64 &&
        g.dist(neg,r.point(0f64,-0.9119215051751063f64,-0.41036467732879783f64))<1e-14f64;
}
fn test_perp_fallback()->Bool {
    return g.perp(r.zero())==r.identity().y && g.perp(r.identity().y)==r.identity().z &&
        g.perp(r.point(1e-9f64,0f64,0f64))==r.identity().y &&
        g.perp(r.point(1.01e-9f64,0f64,0f64))==r.point(0f64,0f64,-1f64) &&
        g.perp(r.point(js.nan(),1f64,2f64))==r.identity().y;
}
// actors/hex.js aim at e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc.
// An opposing limb has no cross axis. The fallback fixes its roll.
fn test_opposing_turn()->Bool {
    let u=g.unit(r.point(1f64,2f64,3f64));
    let v=r.scale(u,-1f64);
    let cross=r.cross(u,v);
    let rot=g.rot(g.norm(cross,g.perp(u)),g.atan2(g.len(cross),r.dot(u,v)));
    return g.dist(rot.x,r.point(0.8f64,0f64,-0.6f64))<1e-14f64 &&
        g.dist(rot.z,r.point(-0.6f64,0f64,-0.8f64))<1e-14f64 &&
        g.dist(r.apply(rot,u),v)<1e-14f64;
}
