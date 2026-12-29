module Studio.PropsAreaTest;
import "../src/props_library.ink" as p;
import "../src/props_layout.ink" as l;
import "../src/props_ground.ink" as g;
import "../src/props_area.ink" as a;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;

// ee23e527 ko-grow.scatter and kpy-props.area, y=0.125, sun=[.4,.8,.4].
fn flat(q:g.Target)->Option<p.Site> {return g.plane(q,0.125f64);}
fn chance(x:p.XZ)->f64 {return if x.x>0f64 {0.9f64} else {0.1f64};}
fn run(o:a.Area)->List<p.Site> {return a.area(o,fn(q)=>1f64,fn(q)=>flat(q));}
fn varied(o:a.Area)->List<p.Site> {return a.area(o,fn(q)=>chance(q),fn(q)=>flat(q));}
fn at(sites:List<p.Site>,i:u32)->p.Site {return sites.at_or(i,p.site(r.zero(),0f64,0f64));}
fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-12f64;}
fn pose(q:p.Site,x:f64,z:f64,s:f64,yaw:f64)->Bool {
    return near(q.p.x,x) && q.p.y==0.125f64 && near(q.p.z,z) && q.n==r.identity().y &&
        near(q.s,s) && near(q.yaw,yaw) && q.center==None;
}
fn test_default_disc_keeps_sun_and_stops_at_quota()->Bool {
    let sites=a.area(a.Area{..a.defaults(),n:4},fn(q)=>1f64,fn(q)=>flat(q));
    let first=at(sites,0);
    let last=at(sites,3);
    return length(sites)==4 && first.sun==Some(1f64) && first.mid==None && last.sun==Some(1f64) &&
        pose(first,0.6005609710801771f64,0.24636889723375063f64,1f64,3.2763372497402177f64) &&
        pose(last,-0.9768597196495109f64,3.506031153750598f64,1f64,6.144616594893661f64);
}
fn test_box_chance_filter_preserves_size_and_yaw_draws()->Bool {
    let s=l.Settings{..l.defaults(),gap:Some(0.35f64),seed: -8f64,size:Some(p.span(0.7f64,1.5f64))};
    let o=a.Area{..a.defaults(),settings:s,box:Some(a.box(-0.8f64,0.6f64,-0.4f64,1f64)),n:5};
    let sites=a.area(o,fn(q)=>chance(q),fn(q)=>flat(q));
    return length(sites)==5 &&
        pose(at(sites,0),0.5034681925550102f64,0.6654867083299904f64,0.8193638328462839f64,0.9662207320918106f64) &&
        pose(at(sites,4),-0.6377162782475353f64,0.5767360131256282f64,0.9807596338912845f64,2.855436353688441f64);
}
fn clumped()->a.Area {
    let s=l.Settings{..l.defaults(),seed:31f64,size:Some(p.span(0.7f64,1.2f64))};
    return a.Area{..a.defaults(),settings:s,n:7,disc:a.disc(2f64,3f64,0.75f64),clumps:Some(a.Clumps{n:3,radius:0.3f64,k:3})};
}
fn test_clumps_taper_sizes_and_retain_lit_center_at_the_global_cap()->Bool {
    let sites=a.area(clumped(),fn(q)=>1f64,fn(q)=>flat(q));
    let first=at(sites,0);
    let last=at(sites,6);
    return length(sites)==7 && first.sun==None && first.mid!=None && first.mid==at(sites,2).mid &&
        first.mid!=at(sites,3).mid && last.mid!=at(sites,5).mid &&
        pose(first,2.1874477551606804f64,2.2303589688655197f64,0.45950933599863025f64,4.710255544044217f64) &&
        pose(last,1.821540844857349f64,2.728033978523765f64,0.6884749214178073f64,1.0035286950782196f64) &&
        last.mid.fold(fn(c)=>near(c.p.x,1.5979753797311758f64) && near(c.p.z,2.5452267276197142f64) &&
            near(c.s,0.7864883934846147f64) && near(c.yaw,1.1276764188320885f64) && c.sun==1f64,fn(u)=>false);
}
fn test_clumps_consume_remaining_attempts_and_allow_children_outside_the_box()->Bool {
    let s=l.Settings{..l.defaults(),gap:Some(0f64)};
    let o=a.Area{..a.defaults(),settings:s,box:Some(a.box(0f64,1f64,0f64,1f64)),clumps:Some(a.Clumps{n:2,radius:0.16f64,k:2})};
    let sites=a.area(o,fn(q)=>1f64,fn(q)=>flat(q));
    return length(sites)==4 && at(sites,1).mid!=at(sites,2).mid &&
        pose(at(sites,0),-0.04025660688563584f64,-0.0687408046226928f64,0.6483767303960446f64,1.3808117172190417f64) &&
        pose(at(sites,3),0.5470318384039794f64,0.4832234665425743f64,0.6436836807907824f64,1.3087087319431474f64);
}
fn test_rejection_limits_and_explicit_zero_gap()->Bool {
    let o=a.Area{..a.defaults(),n:5,box:Some(a.box(0f64,0.12f64,0f64,0.2f64))};
    let dense=a.area(o,fn(q)=>1f64,fn(q)=>flat(q));
    let free=run(a.Area{..o,settings:l.Settings{..o.settings,gap:Some(0f64)}});
    let none=a.area(o,fn(q)=>0f64,fn(q)=>flat(q));
    return length(dense)==1 && length(free)==5 && none==[] &&
        pose(at(dense,0),0.0014045703783631324f64,0.012391651514917612f64,1f64,3.2763372497402177f64);
}
