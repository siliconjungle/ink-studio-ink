module Studio.AnimationSkinMeshTests;
import "../src/animation_skin_mesh.ink" as mesh;
import "../src/animation_noodle.ink" as n;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as r;

// SlateRiggingDraw.eye (e1d8ce65), with KIT.deform.noodle (ee23e527).
fn loopPoint(i:u32)->r.Point {
    let a=6.283185307179586f64*f64_from_u32(i)/32f64;
    return r.point(0.203f64*m.sin(a),0f64,-0.203f64*m.cos(a));
}
fn eye()->Result<mesh.Mesh,String> {
    var points:Buffer<r.Point>=Buffer.empty();
    for i in 0..33 {points=points.push(loopPoint(i));}
    let shape=n.Shape{..n.defaults(),volume:false};
    let curve=n.noodle(r.zero(),r.point(0f64,1.248f64,0f64),None,points.freeze(),128,shape)?;
    let rest=mesh.Mesh{vertices:[
        0.02,0.0,0.01,4.0,5.0,1.0,0.0,0.0,8.0,9.0,10.0,11.0,
        0.02,0.312,0.01,4.0,5.0,0.0,1.0,0.0,8.0,9.0,10.0,11.0,
        0.02,0.624,0.01,4.0,5.0,1.0,0.0,0.0,8.0,9.0,10.0,11.0],indices:[0,1,2]};
    return mesh.repeatMesh(curve,rest,[0f64,0.624f64],Some(1.2479f64));
}
fn check(v:mesh.Mesh)->Bool {
    let a=v.vertices;
    var closed:Bool=true;
    for i in 0..12 {closed=closed && a.at_or(i,0.0)==a.at_or(60+i,1.0);}
    return closed && v.indices==[0,1,2,3,4,5] && length(a)==72 && a.at_or(0,0.0)==-0.0006683286 &&
        a.at_or(6,0.0)==-0.9968081 && a.at_or(11,0.0)==11.0 && a.at_or(12,0.0)==0.19462815 &&
        a.at_or(19,0.0)==1.0 && a.at_or(26,0.0)==0.19462861 && a.at_or(48,0.0)==-0.19462815 &&
        a.at_or(55,0.0)==-1.0;
}
fn test_closed_eye()->Bool {return eye().fold(fn(v)=>check(v),fn(e)=>false);}
