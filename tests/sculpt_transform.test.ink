module Studio.SculptTransformTests;
import "../src/sculpt_transform.ink" as tr;
import "../src/rig.ink" as r;
import "../src/sculpt_capture.ink" as s;

// ee23e527 sculpt.js makeSculpt(makeBuilder(8187)).
fn begin()->s.Sculpt {return s.Sculpt{..s.makeSculpt(),res:0.1f64};}
fn near(a:f64,x:f64)->Bool {return a>x-1e-12f64 && a<x+1e-12f64;}
fn transformed(p:s.Stamp)->Bool {
    let pts=s.samples(p);
    let local=s.sourceLocal(p,r.point(0.8f64,2.1f64,3.2f64));
    let end=pts.at_or(87,r.zero());
    let extent=p.reach==0.024f64 && near(p.part.geometry.bound,0.37416573867739417f64);
    let origin=near(local.x,0f64)&&near(local.y,0.05f64)&&near(local.z,0.1f64);
    let start=length(pts)==88 && pts.at_or(0,r.zero())==r.point(1.25f64,1.95f64,3f64);
    let last=near(end.x,0.7f64)&&near(end.y,2.05f64)&&near(end.z,3.35f64);
    return extent && origin && start && last;
}
fn test_transformSolids_preserves_source_sampling_and_distance()->Bool {
    let options=s.Brush{..s.brush(s.defaults()),reach:0.012f64};
    let a=s.box(begin(),r.point(0.1f64,0f64,0f64),None,r.point(0.1f64,0.05f64,0.15f64),0.02f64,None,options);
    let pose=r.Transform{axes:r.axes(r.point(0f64,0f64,-1f64),r.point(0f64,1f64,0f64),r.point(1f64,0f64,0f64)),
        offset:r.point(1f64,2f64,3f64)};
    let z=tr.transformSolids(s.retain(a),pose,2f64);
    return checkTransform(z);
}
fn checkTransform(z:s.Recipe)->Bool {
    let prepared=s.ready(s.resume(z),8187);
    return near(s.distance(prepared,r.point(1f64,2f64,3.2f64)),-0.1f64) &&
        tr.bounds(z).fold(fn(bound)=>near(bound.min.x,0.6258342613226058f64)&&near(bound.max.z,3.574165738677394f64),fn(u)=>false) &&
        z.solids.map(fn(p)=>transformed(p))==[true];
}
