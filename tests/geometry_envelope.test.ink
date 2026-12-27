module StudioGeometryEnvelopeTests;
import "../src/geometry_envelope.ink" as e;
import "../src/rig.ink" as r;

fn terraces()->e.Envelope {
    let v=[r.point(0f64,-7f64,0f64),r.point(0f64,-7f64,4f64),r.point(4f64,-7f64,0f64),
        r.point(0f64,2f64,0f64),r.point(0f64,4f64,2f64),r.point(2f64,6f64,0f64),
        r.point(0f64,12f64,0f64),r.point(0f64,12f64,2f64),r.point(2f64,12f64,0f64)];
    return e.build(v,[3,4,5,0,1,2,6,8,7,4,4,4,1,2,50,6,7],1e-9f64);
}
fn test_highest_face_and_interpolation()->Bool {
    let field=terraces();
    return length(field.faces)==2 && e.height(field,0.5f64,0.25f64)==Some(3.25f64) &&
        e.height(field,1f64,1f64)==Some(5f64) && e.height(field,0f64,2f64)==Some(4f64);
}
fn test_overhang_miss_and_negative_floor()->Bool {
    let field=terraces();
    return e.height(field,3f64,0.5f64)==Some(-7f64) && e.height(field,3f64,3f64)==None &&
        e.height(field,-1f64,0f64)==None && e.height(e.build([],[],0f64),0f64,0f64)==None;
}
