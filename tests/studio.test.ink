module Studio.Reference;
import "../src/rig.ink" as rig;
import "../src/geometry_math.ink" as math;
import "../src/marks.ink" as marks;
import "../src/noise.ink" as noise;

fn test_geometry_preserves_winding()->Bool {
    let x=rig.Point{x:3f64,y:0f64,z:0f64};
    let y=rig.Point{x:0f64,y:4f64,z:0f64};
    let n=math.cross(x,y);
    let v=math.norm(n,x);
    return n.z==12f64 && v.z==1f64 && math.dot(n,y)==0f64 && math.len(math.add(x,y))==5f64;
}
fn test_round_splat_covariance()->Bool {
    let c=marks.round_mark(0.5f64);
    return c.first.x==0.25f64 && c.first.y==0f64 && c.first.z==0f64 &&
        c.rest.x==0.25f64 && c.rest.y==0f64 && c.rest.z==0.25f64;
}
fn test_noise_wraps_at_negative_cells()->Bool {
    let seed=noise.make_noise(9);
    let here=noise.noise3(seed,-3.75f64,12.5f64,0.25f64);
    let wrapped=noise.noise3(seed,252.25f64,-243.5f64,256.25f64);
    return length(seed.values)==256 && length(seed.permutation)==512 &&
        here==wrapped && here>=0f64 && here<=1f64;
}
