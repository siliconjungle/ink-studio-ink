module Studio.GeometrySweepEdges;
import "../src/geometry_sweep.ink" as w;
import "../src/portscene_services.ink" as sec;
import "../src/rig.ink" as r;

// Pinned kp-curve closed seams disable the axial end correction. A
// repeated station still emits the minimum two sampling intervals.
fn near(x:f64,y:f64)->Bool {return x>y-1e-12f64&&x<y+1e-12f64;}
fn path(points:List<r.Point>)->Result<w.Path,String> {
    let shape=sec.SweepProfile{..w.defaults(),shape:"round"};
    return w.path(points,r.point(0f64,1f64,0f64),shape,0f64);
}
fn end()->r.Point {return r.point(0f64,0f64,0.2f64);}
fn queries(a:w.Path,n:u32,cap:f64,d:f64,t:f64)->Bool {
    let q=r.point(0.05f64,0.01f64,0f64);
    return length(w.samples(a,0.1f64))==n&&near(w.distance(a,r.point(0f64,0f64,-0.1f64)),cap)&&
        near(w.distance(a,q),d)&&near(w.along(a,q),t);
}
fn test_closed_seam()->Bool {
    let pts=[r.zero(),end(),r.point(0.2f64,0.1f64,0.3f64),r.zero()];
    return path(pts).fold(fn(a)=>queries(a,96,0.005282366697681638f64,-0.009644069896350973f64,0.9641091337447918f64),fn(e)=>false);
}
fn test_caps_and_coincident_stations()->Bool {
    return path([r.zero(),end()]).fold(fn(a)=>queries(a,32,0.095f64,-0.005564970983019408f64,0f64),fn(e)=>false)&&
        path([r.zero(),r.zero()]).fold(fn(a)=>queries(a,24,-0.018999999575316905f64,-0.009499999575316906f64,0f64),fn(e)=>false)&&
        path([r.zero()]).fold(fn(a)=>false,fn(e)=>true);
}
