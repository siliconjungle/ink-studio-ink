module Studio.GeometryRoutesStairsTests;
import "../src/geometry_routes_stairs.ink" as t;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_plans.ink" as plan;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn landing()->v.Point {return v.point(2f64,0.62f64,3f64);}
fn direction()->v.Point {return v.point(0f64,0.1f64,5f64);}
fn spec()->t.Options {return t.Options{..t.defaults(),rise:0.17f64,tread:0.23f64};}
fn flat(o:t.Options)->Result<Option<t.Flight>,String> {
    return t.fitStairApproach(landing(),direction(),o,fn(x,z)=>0f64,fn(pt)=>true,fn(pt)=>false);
}
fn flight(result:Result<Option<t.Flight>,String>)->t.Flight {
    let blank=t.Flight{landing:v.zero(),toe:v.zero(),axis:v.zero(),run:0f64,climb:0f64,risers:0f64,tread:0f64,rise:0f64};
    return result.fold(fn(x)=>x,fn(err)=>None).fold(fn(x)=>x,fn(u)=>blank);
}
fn test_shortest_run()->Bool {
    let result=t.fitStairApproach(landing(),direction(),spec(),fn(x,z)=>0f64,fn(pt)=>true,fn(pt)=>false);
    let r=flight(result);
    return r.risers==4f64 && r.tread>=0.23f64 && r.run-4f64*0.23f64<0.06f64 &&
        r.rise*r.risers==0.62f64 && r.axis==v.point(0f64,0f64,1f64) && r.toe==v.point(2f64,0f64,3f64+r.run) &&
        m.abs(r.run-0.9481481481481482f64)<1e-12f64;
}
fn test_mask_gap()->Bool {
    let gap=t.fitStairApproach(landing(),direction(),spec(),fn(x,z)=>0f64,fn(pt)=>pt.z<3.8f64 || pt.z>4f64,fn(pt)=>false);
    return gap==Ok(None);
}
fn test_high_carrier()->Bool {
    let bump=t.fitStairApproach(landing(),direction(),spec(),fn(x,z)=>if z<3.5f64 {0.72f64} else {0f64},fn(pt)=>true,fn(pt)=>false);
    return bump==Ok(None);
}
fn test_initial_overlap()->Bool {
    let inside=t.fitStairApproach(landing(),direction(),spec(),fn(x,z)=>0f64,fn(pt)=>true,fn(pt)=>pt.z<3.12f64);
    return flight(inside).toe.z>3.12f64;
}
fn test_second_overlap()->Bool {
    let again=t.fitStairApproach(landing(),direction(),spec(),fn(x,z)=>0f64,fn(pt)=>true,fn(pt)=>pt.z<3.12f64 || pt.z>3.35f64);
    return again==Ok(None);
}
fn test_probe_limits()->Bool {
    let limited=t.Options{..spec(),step:0.001f64,budget:12};
    let vertical=t.fitStairApproach(landing(),v.point(0f64,1f64,0f64),spec(),fn(x,z)=>0f64,fn(pt)=>true,fn(pt)=>false);
    return flat(limited)==Err("Stair approach exceeds its probe budget") &&
        vertical==Err("A stair approach needs a landing, horizontal direction, finite constraints and a bounded carrier") &&
        flat(t.Options{..spec(),minRun:0f64})==vertical && flat(t.Options{..spec(),budget:2049})==vertical;
}
fn test_missing_carrier()->Bool {
    let missing=t.fitStairApproach(landing(),direction(),spec(),fn(x,z)=>js.nan(),fn(pt)=>true,fn(pt)=>false);
    return missing==Err("Stair approach height must be finite");
}
fn triangle()->List<p.UV> {return [p.uv(1f64,2f64),p.uv(3f64,2f64),p.uv(2f64,3f64)];}
fn dock(points:List<p.UV>,width:f64)->t.Options {
    return t.Options{..spec(),platform:Some(t.Platform{outline:points,width:width})};
}
fn test_faceted_dock()->Bool {
    let fit=t.fitStairApproach(landing(),direction(),dock(triangle(),0.6f64),fn(x,z)=>0f64,fn(pt)=>true,fn(pt)=>false);
    let r=flight(fit);
    let back=flight(flat(dock(plan.reverse(triangle()),0.6f64)));
    return r.landing.z<2.71f64 && r.landing.z>2.69f64 && m.abs(r.landing.z-2.6943431457505076f64)<1e-12f64 &&
        m.abs(r.landing.z-back.landing.z)<1e-12f64 && flat(dock(triangle(),3f64))==Ok(None);
}
fn dockChecks()->Bool {
    let a=p.uv(1f64,2f64);
    let b=p.uv(3f64,2f64);
    let c=p.uv(3f64,3f64);
    let d=p.uv(1f64,3f64);
    return flat(dock([a,a,b,c,d],0.5f64))==Err("Stair docking needs distinct outline edges") &&
        flat(dock([a,b,a],0.5f64))==Err("Stair docking needs nonzero area") &&
        flat(dock([a,b,c],0f64))==Err("Stair docking needs a convex XZ outline and positive width");
}
fn test_dock_limits()->Bool {
    let cut=[p.uv(1f64,2f64),p.uv(3f64,2f64),p.uv(3f64,3f64),p.uv(2f64,2.25f64),p.uv(1f64,3f64)];
    let fit=t.fitStairApproach(landing(),direction(),dock(cut,0.6f64),fn(x,z)=>0f64,fn(pt)=>true,fn(pt)=>false);
    return fit==Err("Stair docking requires a convex outline") && dockChecks();
}
