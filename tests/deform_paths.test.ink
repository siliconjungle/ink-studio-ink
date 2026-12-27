module Studio.DeformPathTests;
import "../src/animation_spine.ink" as spine;
import "../src/animation_noodle.ink" as noodle;
import "../src/rig.ink" as r;
import "../src/animation_deform.ink" as d;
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

fn crest(path:spine.Spine)->Bool {
    let f=spine.frameAt(path,0.45f64);
    return m.dist(f.c,r.point(-0.4395963529689726f64,2.3090770111480285f64,-0.14402553938358534f64))<1e-12f64 &&
        m.dist(f.d,r.point(0.6914315924739965f64,0.6434185090568199f64,0.32853458742113034f64))<1e-12f64 &&
        m.dist(f.b,r.point(0.4288442394186326f64,0.0004267468733877011f64,-0.9033783461012119f64))<1e-12f64 &&
        m.dist(r.cross(f.t,f.d),f.b)<1e-12f64;
}
fn test_crest_frame()->Bool {
    let stations=[r.point(-0.107f64,2.044f64,0f64),r.point(-0.468f64,2.353f64,-0.158f64),
        r.point(-0.389f64,2.674f64,-0.154f64),r.point(0.126f64,2.681f64,0.059f64)];
    return spine.spine(stations,25).fold(fn(s)=>crest(s),fn(e)=>false);
}
fn checkLoop(b:noodle.Noodle)->Bool {
    let pts=noodle.pose(b,[r.point(0f64,0.213f64,0f64),r.point(0.04f64,1.3f64,0.02f64)]);
    return m.dist(pts.at_or(0,r.zero()),r.point(0.17828084638483818f64,0f64,-0.09700247512499349f64))<1e-12f64 &&
        m.dist(pts.at_or(1,r.zero()),r.point(0.05317067842893632f64,-0.04146902231105956f64,-0.1904620917226402f64))<1e-12f64;
}
fn test_hawser_beyond_end()->Bool {
    let shape=noodle.Shape{..noodle.defaults(),volume:false};
    return noodle.noodle(r.zero(),r.point(0f64,1.248f64,0f64),None,loopPoints(),128,shape)
        .fold(fn(b)=>checkLoop(b),fn(e)=>false);
}
fn test_chest()->Bool {
    let rest=d.bodyRest(r.point(0f64,0.332f64,-0.055f64),r.identity().y,Some(r.identity().x),0.553f64);
    let pose=d.Body{..rest,stretch:0.82f64,waist:-0.0504f64,bendX:0.0216f64,bendZ:0.1876f64};
    let points=d.bodyPose(pose,[r.point(0.1f64,0.539f64,-0.2f64),rest.base]);
    return m.dist(points.at_or(0,r.zero()),r.point(0.1127112653533503f64,0.5017400000000001f64,-0.20994986723975398f64))<1e-12f64 &&
        points.at_or(1,r.zero())==rest.base;
}

// K.spine at ee23e527e767bd90a47edc8a817c6774dbfd7a83. Thumb from
// actors/ink-skin.js (t=0, full size, grab=0) and idle shoulder controls
// from actors/ink-poses.js at e1d8ce650ac93bf3b952ac1a9534eec9da2aa4fc.
fn station(path:spine.Spine,i:u32,want:f64)->Bool {
    return spine.lenAt(path,i).fold(fn(v)=>m.abs(v-want)<1e-12f64,fn(unit)=>false);
}
fn thumb(path:spine.Spine)->Bool {
    return length(path.path.c)==24 && spine.lenAt(path,0)==None && spine.lenAt(path,1)==Some(0f64) &&
        station(path,2,0.6393598009877376f64) && station(path,3,1.1701777099209751f64) &&
        station(path,4,1.7379936714137587f64) && station(path,4294967295,1.7379936714137587f64) &&
        m.dist(path.path.c.at_or(11,r.zero()),r.point(-1.069198342144792f64,0.09265857919136283f64,0.28491057481422255f64))<1e-12f64 &&
        m.dist(path.path.c.at_or(23,r.zero()),r.point(-0.8608805267103458f64,0.5689996141381991f64,0.9109992425787949f64))<1e-12f64;
}
fn test_thumb_stations()->Bool {
    let points=[r.point(-0.363f64,-0.168f64,0f64),r.point(-0.951f64,-0.028f64,0.196f64),
        r.point(-1.15f64,0.347f64,0.484f64),r.point(-0.8608800000000001f64,0.569f64,0.911f64)];
    return spine.spine(points,23).fold(fn(path)=>thumb(path),fn(e)=>false);
}
fn test_shoulder_stations()->Bool {
    let points=[r.point(-0.22f64,1.19f64,0.18f64),r.point(0.42f64,0.84f64,0.17f64),
        r.point(0.93f64,0.73f64,0.16f64),r.point(1.04f64,1.016f64,0.11f64)];
    return spine.spine(points,19).fold(fn(s)=>length(s.path.c)==20 && station(s,2,0.7300586713437288f64) &&
        station(s,3,1.2582402131525718f64) && station(s,4,1.5842740240560886f64) &&
        m.dist(s.path.c.at_or(9,r.zero()),r.point(0.4389599980832455f64,0.8325130956493711f64,0.1696980030057816f64))<1e-12f64,
        fn(e)=>false);
}
fn vertical(s:spine.Spine)->Bool {
    let edge=spine.frameAt(s,3f64);
    return edge.d==r.identity().z && edge.t==r.identity().y && edge.b==r.identity().x &&
        m.abs(edge.c.y-1.9998990001f64)<1e-12f64 && spine.frameAt(s,-1f64).c==r.zero();
}
fn test_vertical_back_uses_perp()->Bool {
    return spine.spine([r.zero(),r.point(0f64,2f64,0f64)],2).fold(fn(s)=>vertical(s),fn(e)=>false);
}
