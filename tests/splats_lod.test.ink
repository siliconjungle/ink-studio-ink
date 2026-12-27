module TestSplatBrushLod;
import "../src/rig.ink" as r;
import "../src/splats_lod.ink" as lod;

fn mark(x:f64,y:f64,z:f64,radius:f64)->lod.Brush {
    return lod.Brush{point:r.point(x,y,z),radius:radius};
}
fn test_order_is_stable_under_replacement_and_equal_width()->Bool {
    let a=mark(0f64,0f64,0f64,1f64);
    let b=mark(0f64,3f64,0f64,2f64);
    let c=mark(0.49f64,0f64,-0.5f64,2f64);
    return lod.dominant([a,b,c,c,b],1f64)==[2,1] && lod.dominant([a,b],0f64)==[] &&
        lod.dominant([],1f64)==[];
}
fn test_signed_voxels_and_full_coordinate_comparison()->Bool {
    let a=mark(-0.501f64,0f64,0f64,0.1f64);
    let b=mark(127f64,-1f64,0f64,2f64);
    let c=mark(0f64,0f64,0f64,1f64);
    let d=mark(4294967296f64,0f64,0f64,1f64);
    return lod.dominant([a,b,c,d],1f64)==[0,1,2,3];
}
