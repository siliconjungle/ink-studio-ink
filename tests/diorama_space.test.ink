module Studio.DioramaSpaceTest;
import "../src/diorama_space.ink" as s;
import "../src/portauthor_data_text.ink" as data;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;
import "std:json" as j;

fn read(text:String)->j.Json {return data.parse(text).fold(fn(v)=>v,fn(e)=>j.null());}
fn posed()->j.Json {
    return read("{\"at\":[0.44,0.57,-0.13],\"transform\":{\"translation\":[0.81,-0.2,0.3],\"rotation\":[0.32,0.45,0.08],\"scale\":1.23},\"restAffine\":{\"matrix\":[1,0.2,0,0.3,1,0.5,-0.2,0,-0.9],\"position\":[3,-2,1]}}");
}
fn near(a:r.Point,b:r.Point)->Bool {return g.dist(a,b)<1e-13f64;}
fn test_builder_axes_and_sheared_point_round_trip()->Bool {
    let rows=s.axes(r.point(0.32f64,0.45f64,0.08f64));
    let space=s.resolve(posed()).fold(fn(a)=>a,fn(e)=>s.identity());
    let p=r.point(-0.1f64,0.32f64,0.71f64);
    let moved=s.point(space,p);
    return near(rows.x,r.point(0.9571338613417315f64,0.07195895461994249f64,-0.280564930672157f64)) &&
        near(moved,r.point(3.8076724469205194f64,-1.5841201598187848f64,-0.1723234453480621f64)) &&
        near(s.inverse(space,moved),p);
}
fn test_affine_normals_and_directions_use_different_matrices()->Bool {
    let space=s.resolve(posed()).fold(fn(a)=>a,fn(e)=>s.identity());
    let n=g.unit(r.point(0.2f64,0.8f64,-0.045f64));
    let out=s.normal(space,n);
    return near(s.direction(space,n),r.point(0.4571160709912926f64,1.1473580330236786f64,-0.3326620768848637f64)) &&
        near(out,r.point(0.038980722805437185f64,0.9840930785030861f64,0.17332430900449147f64)) &&
        near(s.inverseDirection(space,out),n) && s.inverseDirection(s.identity(),r.point(1f64,2f64,3f64))==r.point(1f64,2f64,3f64);
}
fn test_sculpt_rejects_extreme_scene_graph_scales()->Bool {
    let error="A sculpt affine needs usable distance and sampling scales";
    return s.resolve(read("{\"restAffine\":{\"scale\":1025}}"))==Err(error) &&
        s.resolve(read("{\"restAffine\":{\"scale\":0.00001}}"))==Err(error) && s.resolve(read("{}"))==Ok(s.identity());
}
