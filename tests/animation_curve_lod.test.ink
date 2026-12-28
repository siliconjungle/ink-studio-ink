module Studio.AnimationCurveLodTests;
import "../src/animation_curve_draw.ink" as draw;
import "../src/animation_curve_lod.ink" as lod;
import "../src/animation_skin.ink" as skin;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;
import "../src/splats_drivers.ink" as drivers;
// CurveSplat.carrier followed by CurveLod.measureGroup at ee23e527.
fn row(out:Buffer<f32>,x:f64,y:f64,radius:f64,half:f64)->Buffer<f32> {
    let v=radius*radius;
    let a=out.push(f32_from_f64(x)).push(f32_from_f64(y)).push(-10.0).push(1.0);
    let b=a.push(f32_from_f64(v)).push(0.0).push(0.0).push(0.0);
    let c=b.push(f32_from_f64(v+half*half/3f64)).push(0.0).push(f32_from_f64(v)).push(0.0);
    return c.push(f32_from_f64(radius)).push(f32_from_f64(half)).push(0.0).push(-1048580.0);
}
fn rows()->lod.Rows {
    let a=row(Buffer.empty(),-0.1f64,1f64,0.03f64,1f64);
    let b=row(a,0.1f64,1f64,0.03f64,1f64);
    let c=row(b,0f64,0.5f64,0.13f64,0.5f64);
    let data=row(c,0f64,1.5f64,0.13f64,0.5f64);
    return lod.rows(data.freeze(),[1.0,0.0,1.0,1.0,0.0,1.0,0.0, 1.0,0.0,1.0,1.0,0.0,1.0,0.0,
        1.0,0.0,0.5,1.0,0.0,1.0,0.0, 1.0,0.5,1.0,1.0,0.0,1.0,0.0]);
}
fn group()->lod.Group {
    return lod.Group{proxy:lod.Range{first:2,end:4},detail:[lod.Range{first:0,end:1},lod.Range{first:1,end:2}]};
}
fn cam(ortho:Bool)->lod.Camera {
    return lod.Camera{view:skin.identity(),near:0.01f64,ortho:ortho,focal:if ortho {3f64} else {30f64},artScale:1f64};
}
fn test_view_measurements()->Bool {
    let a=lod.measureGroup(rows(),cam(true),group(),false,lod.thresholds());
    let b=lod.measureGroup(rows(),cam(false),group(),false,lod.thresholds());
    return a.valid && b.valid && m.abs(a.width-0.17999999875078787f64)<1e-12f64 &&
        m.abs(a.spacing-0.6000000089407036f64)<1e-12f64 && m.abs(b.width-0.1841259039375162f64)<1e-12f64 &&
        m.abs(b.spacing-0.6199713953119306f64)<1e-12f64;
}
fn test_position_callback()->Bool {
    let centers=[r.point(-0.10000000149011612f64,1f64,-10f64),r.point(0.10000000149011612f64,1f64,-10f64),
        r.point(0f64,0.5f64,-10f64),r.point(0f64,1.5f64,-10f64)];
    let v=lod.Rows{..rows(),positions:centers};
    let a=lod.measureGroup(v,cam(false),group(),false,lod.thresholds());
    return m.abs(a.width-0.18412590399208187f64)<1e-12f64 && m.abs(a.spacing-0.619971395495664f64)<1e-12f64;
}
fn test_coverage_guards()->Bool {
    let stats=drivers.Stats{groups:0f64,grouped:0f64,blending:0f64,individual:0f64,proxySpans:0f64,replacedSpans:0f64};
    let v=rows();
    let t=lod.thresholds();
    let active=lod.coverage(v,cam(true),group(),t,false,false,stats);
    let held=lod.coverage(v,cam(true),group(),t,false,true,stats);
    let timed=lod.Rows{..v,timing:[1.0]};
    return active.fold(fn(a)=>a.stats.blending==1f64 && length(a.marks)==3,fn(err)=>false) &&
        held.fold(fn(a)=>a.stats.individual==1f64 && a.requested>0f64,fn(err)=>false) &&
        !lod.measureGroup(timed,cam(true),group(),false,t).valid && lod.coverage(v,cam(true),group(),t,true,false,stats)==None;
}
// CurveLod.coverageFrame on the same four original rows. Reserved
// guides have zero opacity until selected by the draw.
fn packet(focal:f64,parts:List<u32>)->draw.Draw {
    let a=draw.Aggregate{group:group(),thresholds:lod.thresholds(),opacity:0.75f64,protected:false};
    let v=lod.Rows{..rows(),alpha:[1f64,1f64,0f64,0f64]};
    return draw.coverageFrame(v,lod.Camera{..cam(true),focal:focal},[a],[0,1,2,3],parts,false);
}
fn test_coverage_draw()->Bool {
    let far=packet(1f64,[]);
    let mid=packet(3f64,[]);
    let near=packet(6f64,[]);
    return far.rows.map(fn(a)=>a.index)==[2,3] && far.stats.replacedSpans==2f64 &&
        mid.rows.map(fn(a)=>a.code)==[6f64,6f64,-6f64,-6f64] && mid.rows.map(fn(a)=>a.opacity)==[1f64,1f64,0.75f64,0.75f64] &&
        near.rows.map(fn(a)=>a.index)==[0,1] && packet(1f64,[0,1]).rows==near.rows;
}
fn test_strand_visibility()->Bool {
    var n:u32=0;
    var ok:Bool=true;
    for x in 0..4 {for y in 0..4 {
        let detail=draw.visible(6f64,x,y);
        ok=ok && detail!=draw.visible(-6f64,x,y);
        if detail {n=n+1;}
    }}
    return ok && n==6;
}
