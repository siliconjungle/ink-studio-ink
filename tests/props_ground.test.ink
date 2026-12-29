module Studio.PropsGroundTest;
import "../src/props_library.ink" as p;
import "../src/props_ground.ink" as g;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;

fn sample(f:g.Field,scatter:Bool,lift:f64)->g.Target {
    return g.target(f,p.xz(-1f64,2f64),0.17f64,0.8f64,scatter,lift);
}
fn test_ground_height_sentinels_and_filter_endpoints()->Bool {
    let f=g.field();
    let a=sample(f,true,0f64);
    let b=sample(f,false,0f64);
    let t=sample(g.Field{..f,height:Some(p.span(-0.4f64,0.25f64)),top:0f64,depth:0f64},false,0f64);
    return g.plane(a,1e8f64)!=None && g.plane(a,-1e8f64)!=None && g.plane(a,1e9f64)==None &&
        g.plane(b,1e8f64)==None && g.plane(b,-1e8f64)==None && g.plane(t,-0.4f64)!=None &&
        g.plane(t,0.25f64)!=None && g.plane(t,0.250001f64)==None && t.field.depth==30f64 && t.field.top==0f64;
}
fn incline(q:r.Point)->f64 {return q.y-0.5f64*q.x+0.25f64*q.z;}
fn inclined(q:g.Target)->Option<p.Site> {return g.ground(q,-1f64,fn(a)=>incline(a));}
fn steepPlane(q:g.Target)->Option<p.Site> {return g.ground(q,-1f64,fn(a)=>a.y-2f64*a.x);}
fn constant(q:g.Target)->Option<p.Site> {return g.ground(q,0f64,fn(a)=>0f64);}
fn test_gradient_and_distinct_slope_upper_bounds()->Bool {
    let narrow=g.Field{..g.field(),slope:p.span(0.8f64,0.85f64)};
    let flat=sample(narrow,false,0f64);
    let slope=inclined(flat);
    let rejected=inclined(sample(narrow,true,0f64));
    let steep=steepPlane(flat);
    return rejected==None && steep==None && constant(flat)==None &&
        slope.fold(fn(s)=>m.dist(s.n,r.unit(r.point(-0.5f64,1f64,0.25f64)))<1e-13f64 &&
            s.s==0.8f64 && s.yaw==0.17f64 && s.sun==None && s.p==r.point(-1f64,-1f64,2f64),fn(u)=>false);
}
fn ledge(q:g.Target,lift:f64,gap:f64)->Option<p.Site> {
    return g.ground(q,0f64,fn(a)=>if a.y>lift {gap} else {a.y});
}
fn test_clearance_uses_the_specific_lift_and_strict_cutoff()->Bool {
    let wall=sample(g.field(),false,0.05f64);
    let ring=sample(g.field(),false,0.04f64);
    let top=ledge(wall,0.045f64,0.009f64);
    let low=ledge(ring,0.045f64,0.009f64);
    let exact=ledge(wall,0.045f64,0.01f64);
    return top==None && low!=None && exact!=None;
}
fn test_scatter_marches_sun_and_keeps_shade_boundaries()->Bool {
    let f=g.Field{..g.field(),sun:r.identity().y,shade:Some(p.span(0f64,0f64))};
    let q=sample(f,true,0f64);
    let blocked=ledge(q,0.2f64,0f64);
    let soft=ledge(sample(g.Field{..f,shade:None},true,0f64),0.2f64,0.05f64);
    return g.plane(q,0f64)==None && blocked.fold(fn(v)=>v.sun==Some(0f64),fn(u)=>false) &&
        soft.fold(fn(v)=>v.sun.fold(fn(lit)=>m.abs(lit-0.3f64/2.02f64)<1e-13f64,fn(u)=>false),fn(u)=>false);
}
fn plane(q:g.Target,height:f64)->Option<p.Site> {return g.project(q,fn(a)=>a.y-height);}
fn test_project_casts_down_with_top_and_depth()->Bool {
    let f=g.Field{..g.field(),top:0.3f64};
    let q=sample(f,false,0f64);
    let hit=plane(q,0f64);
    let inside=plane(q,0.45f64);
    let short=plane(sample(g.Field{..f,depth:0.2f64},false,0f64),0f64);
    return hit.fold(fn(s)=>m.abs(s.p.y-0.003f64)<1e-13f64 && s.n==r.identity().y,fn(n)=>false) &&
        inside==None && short==None;
}
