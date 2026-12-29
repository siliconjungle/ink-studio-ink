module Studio.PropsLayoutTest;
import "../src/props_library.ink" as p;
import "../src/props_ground.ink" as g;
import "../src/props_layout.ink" as l;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as math;

// ee23e527 kpy-props with a plane at y=0.125. Sites are checked in
// insertion order. Pose and candidate order both affect assignment.
fn flat(t:g.Target)->Option<p.Site> {return g.plane(t,0.125f64);}
fn route()->List<p.XZ> {return [p.xz(0f64,0f64),p.xz(0f64,0f64),p.xz(1.1f64,0f64),p.xz(1.1f64,0.71f64)];}
fn got(sites:List<p.Site>,i:u32)->p.Site {return sites.at_or(i,p.site(r.zero(),0f64,0f64));}
fn near(a:f64,b:f64)->Bool {return math.abs(a-b)<1e-12f64;}
fn matchSite(q:p.Site,x:f64,z:f64,yaw:f64,s:f64)->Bool {
    return near(q.p.x,x) && q.p.y==0.125f64 && near(q.p.z,z) && near(q.yaw,yaw) && near(q.s,s) &&
        q.n==r.identity().y && q.sun==None && q.mid==None;
}
fn along(path:List<p.XZ>,o:l.Along)->List<p.Site> {return l.along(path,o,fn(t)=>flat(t));}
fn wall(o:l.Wall)->List<p.Site> {return l.wallBase(o,fn(t)=>flat(t));}
fn ring(o:l.Around)->List<p.Site> {return l.around(o,fn(t)=>flat(t));}
fn test_path_ignores_degenerate_edges_and_draws_both_sides_in_order()->Bool {
    let o=l.pathOptions();
    let path=route();
    let places=l.along(path,o,fn(t)=>flat(t));
    let same=along(path.drop(1),l.Along{..o,every:0f64});
    return length(places)==9 && places==same &&
        matchSite(got(places,0),0.05961867542937398f64,0.31701193280518053f64,1.7637993571956199f64,1f64) &&
        matchSite(got(places,8),0.7628359530493618f64,0.6213041374739259f64,0.09523782161995768f64,1f64) &&
        along(path,l.Along{..o,skip:1f64})==[] && along([],o)==[] && along(path,l.Along{..o,every: -1f64})==[];
}
fn test_path_faces_tangent_or_away_and_consumes_size_only_if_supplied()->Bool {
    let left=l.Settings{..l.defaults(),seed: -4f64,size:Some(p.span(0.8f64,1.2f64))};
    let right=l.Settings{..l.defaults(),seed:2f64};
    let side=l.Along{..l.pathOptions(),settings:left,off:0.2f64,spread:0f64,every:0.45f64,skip:0f64,side:"left",face:"along"};
    let a=l.along(route(),side,fn(t)=>flat(t));
    let b=along(route(),l.Along{..l.pathOptions(),settings:right,side:"right",face:"away",skip:0f64});
    return length(a)==2 && length(b)==5 &&
        matchSite(got(a,0),0.4349658260936849f64,0.2f64,0.17625219700857997f64,1.026809795293957f64) &&
        matchSite(got(a,1),0.9054909427114761f64,0.2f64,0.11997953387908637f64,1.1038498256355525f64) &&
        matchSite(got(b,0),0.22027528330218046f64,-0.3342355266306549f64,1.5935694212701659f64,1f64) &&
        matchSite(got(b,4),1.4047041353676468f64,0.5265049226162954f64,0.2491186718456447f64,1f64);
}
fn rotated()->l.Wall {
    let o=l.Settings{..l.defaults(),size:Some(p.span(0.3f64,0.8f64))};
    return l.Wall{..l.wallOptions(),settings:o,box:Some(l.box(0.4f64,-0.7f64,0.5f64,0.3f64)),
        yaw:0.4f64,sides:Some([3,0]),reach:0.2f64,every:0.31f64,skip:0.55f64,corners:1};
}
fn test_wall_rotates_selected_sides_and_draws_corner_trials_after_skips()->Bool {
    let o=rotated();
    let a=l.wallBase(o,fn(t)=>flat(t));
    let b=wall(l.Wall{..o,sides:Some([0,3,3])});
    return length(a)==5 && a==b && wall(l.Wall{..o,sides:Some([])})==[] &&
        matchSite(got(a,0),1.070403867868293f64,-0.6469061409829866f64,1.4302150358355161f64,0.6277834318578244f64) &&
        matchSite(got(a,4),0.97028820298673f64,-0.9052681633001197f64,2.59748272952205f64,0.6509633850771934f64) &&
        length(wall(l.Wall{..o,skip:1f64}))>0 && wall(l.Wall{..o,skip:1f64,corners:0})==[];
}
fn test_wall_outward_normal_follows_each_directed_segment()->Bool {
    let origin=p.xz(0f64,0f64);
    let turn=p.xz(1f64,0f64);
    let sides=[l.Segment{a:origin,b:origin},l.Segment{a:origin,b:turn},l.Segment{a:turn,b:p.xz(1f64,2f64)}];
    let o=l.Wall{..l.wallOptions(),settings:l.Settings{..l.defaults(),seed:10f64},walls:sides,corners:0,skip:0.25f64,every:0.55f64};
    let a=l.wallBase(o,fn(t)=>flat(t));
    return length(a)==5 && a==wall(l.Wall{..o,walls:sides.drop(1)}) && wall(l.wallOptions())==[] &&
        matchSite(got(a,0),0.13804780321079307f64,-0.14388424200913869f64,3.3530645272047304f64,1f64) &&
        matchSite(got(a,4),1.08147309103515f64,1.4388517679646613f64,1.492889054948699f64,1f64);
}
fn test_around_shared_center_quota_and_arc_retries_preserve_next_stream()->Bool {
    let a=p.xz(1f64,2f64);
    let b=p.xz(-1f64,1f64);
    let settings=l.Settings{..l.defaults(),seed: -3f64,size:Some(p.span(0.8f64,1.2f64))};
    let o=l.Around{..l.ringOptions([a,a,b]),settings:settings,n:3,radius:0.5f64,reach:0.25f64,arc:p.span(0.25f64,1.5f64)};
    let sites=l.around(o,fn(t)=>flat(t));
    return length(sites)==6 && sites==ring(l.Around{..o,centers:[a,b]}) &&
        got(sites,2).center==Some(a) && got(sites,3).center==Some(b) &&
        matchSite(got(sites,0),1.4669643825793552f64,2.2090552200182882f64,1.1140367235975208f64,0.9877327802591026f64) &&
        matchSite(got(sites,5),-0.848703767942496f64,1.4911200481658584f64,0.2240156431048353f64,1.0282032772898675f64);
}
fn test_around_spacing_can_exhaust_trials_and_zero_radius_falls_back()->Bool {
    let c=p.xz(0f64,0f64);
    let settings=l.Settings{..l.defaults(),gap:Some(0.95f64)};
    let o=l.Around{..l.ringOptions([c]),settings:settings,n:0,radius:0f64,reach:0f64};
    let sites=l.around(o,fn(t)=>flat(t));
    let blocked=l.around(o,fn(t)=>None);
    return length(sites)==1 && blocked==[] &&
        matchSite(got(sites,0),0.16867226055114715f64,0.10746938410806095f64,0.8027916101604646f64,1f64) &&
        length(ring(l.Around{..o,settings:l.Settings{..settings,gap:Some(0f64)}}))==6 &&
        ring(l.ringOptions([]))==[];
}
