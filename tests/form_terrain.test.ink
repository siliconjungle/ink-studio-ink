module TestStudioFormTerrain;
import "../src/form_terrain.ink" as f;
import "../src/form_stone.ink" as s;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as m;
import "../src/geometry_sdf.ink" as sdf;
fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-7f64;}
fn test_mud_curl_and_fissure()->Bool {
    let a=f.mud(f.clay(),1f64,0f64);
    let b=f.mud(f.clay(),-1f64,0f64);
    return near(a.height,-0.050401695155203916f64) && near(a.crack,0.8273959369112943f64) &&
        near(b.height,0.004658126782805926f64) && b.crack==0f64;
}
fn test_step_nose_and_last_depth()->Bool {
    let steps=f.steps(f.stairway(r.zero()));
    let empty=f.Block{axes:r.identity(),local:[],center:r.zero(),planes:[],round:0f64};
    let a=steps.at_or(0,empty);
    let b=steps.at_or(4,empty);
    let nose=a.planes.at_or(6,s.plane(r.zero(),0f64));
    return length(steps)==5 && length(f.samples(a,0.1f64))==373 && near(a.center.x,0.010220112251322822f64) && near(a.center.z,-0.288f64) &&
        near(nose.d,0.24107155777643524f64) && near(b.center.z,-1.62f64) && near(b.center.y,0.8933361321811901f64) &&
        f.distance(a,a.center)<0f64 && f.distance(a,r.point(0f64,0.2f64,0f64))>0f64;
}
fn slope(x:f64,z:f64)->f64 {return x*0.2f64;}
fn checkRail(rail:f.Rail)->Bool {
    let mid=rail.points.at_or(1,r.zero());
    return near(mid.x,2.486977546421976f64) && near(mid.y,1.19f64) && near(sdf.distance(f.tube(rail),mid),-0.025f64);
}
fn test_fence_lean_breaks_sag_and_tube()->Bool {
    let rails=f.fence([r.zero(),r.point(3f64,0f64,0f64)],slope,f.timber());
    let empty=f.Rail{points:[],base:0f64,tip:0f64};
    let post=rails.at_or(0,empty);
    let top=post.points.at_or(1,r.zero());
    return length(rails)==9 && near(top.x,-0.11608791754785767f64) && near(top.y,0.9740440045893604f64) &&
        checkRail(rails.at_or(8,empty));
}
fn test_basalt_neighbours_seams_and_exposed_samples()->Bool {
    let grid=f.columns(f.Basalt{..f.basalt(),extent:1f64});
    return length(grid.cells)==7 && near(grid.center.y,-0.24409258460145788f64) &&
        near(f.columnDistance(grid,r.point(0f64,1.5f64,0f64)),-0.01181483079708423f64) &&
        near(f.columnDistance(grid,r.point(0.3f64,0f64,0f64)),0.00988148966000002f64) &&
        length(f.columnSamples(grid,0.2f64))==997;
}
fn custom(c:f.Column)->Option<f.Column> {
    if c.x>0f64 || c.z!=0f64 {return None;}
    return Some(f.Column{..c,top:2f64+c.x,tiltX:0.3f64,tiltZ: -0.1f64});
}
fn test_column_selector_replaces_radius_and_top()->Bool {
    let grid=f.selectedColumns(f.Basalt{..f.basalt(),extent:1f64},custom);
    return length(grid.cells)==4 && near(grid.cells.at_or(0,f.emptyCell()).x,-1.818653347947321f64) &&
        near(f.columnDistance(grid,r.point(0.1f64,2f64,0.1f64)),-0.02f64) &&
        f.columnDistance(grid,r.point(2f64,0f64,0f64))==1f64;
}
