module Studio.AuthorUVPackTests;
import "../src/portauthor_uv.ink" as u;
import "../src/portauthor_uv_pack.ink" as pack;
import "../src/portmesh_core.ink" as k;
import "../src/rig.ink" as r;
fn uv(x:f64,y:f64)->k.UV {return k.UV{x:x,y:y};}
fn panels(two:Bool)->Result<u.Layout,String> {
    let pts=[r.zero(),r.point(2f64,0f64,0f64),r.point(2f64,1f64,0f64),r.point(0f64,1f64,0f64)];
    let a=uv(0f64,0f64);
    let b=uv(1f64,1f64);
    let coords=[a,uv(1f64,0f64),b,a,b,uv(0f64,1f64)];
    let single=u.input("panel",pts,[0,1,2,0,2,3],coords);
    let pair=u.input("two",pts.concat(pts.map(fn(q)=>r.add(q,r.point(4f64,0f64,0f64)))),[0,1,2,0,2,3,4,5,6,4,6,7],coords.concat(coords));
    let mesh=u.fromTriangles(if two {pair} else {single})?;
    return u.inspect(mesh,[]);
}
fn plan(two:Bool,o:pack.Options)->Result<pack.Plan,String> {
    let a=panels(two)?;
    return pack.prepare(a,a.revision,o);
}
// ee23e527 p04zjb-whole-asset-uv.js. Square UVs on a 2:1 panel
// exceed the default stretch ceiling and project along the shared diagonal.
fn test_projection_or_preserve_authored()->Bool {
    return plan(false,pack.defaults()).fold(fn(q)=>q.canCommit&&q.layout.revision=="tg-mxaefw-x6a5kw"&&
        q.charts.map(fn(c)=>c.method)==["planar"],fn(e)=>false)&&
        plan(false,pack.Options{..pack.defaults(),maxStretch:3f64}).fold(fn(q)=>q.layout.revision=="to-bfhxbi-1l125q2",fn(e)=>false);
}
fn test_overlapping_inputs_on_two_pages()->Bool {
    return plan(true,pack.defaults()).fold(fn(q)=>q.canCommit&&q.before.overlapCount==2&&q.after.fold(fn(v)=>v.clean,fn(n)=>false)&&
        q.tiles.map(fn(x)=>x.material)==["default","uv-page-2"]&&q.layout.revision=="1kb-1u527gu-c7q1my",fn(e)=>false);
}
fn test_pack_same_sheet()->Bool {
    return plan(true,pack.Options{..pack.defaults(),maxStretch:3f64}).fold(fn(q)=>q.canCommit&&length(q.tiles)==1&&
        q.layout.revision=="1ke-lrxnuz-17w8g5r",fn(e)=>false);
}
fn test_tile_budget_rolls_back()->Bool {
    return plan(true,pack.Options{..pack.defaults(),maxTiles:1,atlas:u.atlas(36,24)}).fold(fn(q)=>!q.canCommit&&
        q.error=="tile-budget"&&length(q.tiles)==0&&q.layout.revision=="18b-hxn4vy-13ojvca",fn(e)=>false);
}
fn test_held_island_blocks_reserved_page()->Bool {
    let opts=pack.Options{..pack.defaults(),maxStretch:3f64,protectFaces:["f/0"],reserved:["uv-page-2"]};
    return plan(true,opts).fold(fn(q)=>q.canCommit&&q.layout.revision=="1ep-1c3hgto-1c9catk"&&q.heldFaces==["f/0","f/1"]&&
        q.tiles.map(fn(v)=>v.material)==["default","uv-page-2-1"]&&q.work==4,fn(e)=>false);
}
fn measured()->Result<Bool,String> {
    let a=panels(true)?;
    let report=pack.validate(a,pack.defaults())?;
    let metrics=report.measurements.map(fn(q)=>q.metric);
    return Ok(report.complete&&!report.clean&&report.overlapCount==2&&report.failedFaces==a.keys.faces&&
        foldl(metrics,true,fn(q)=>fn(ok)=>ok&&q.stretch==2f64&&q.density>44.547727214751f64&&q.density<44.547727214754f64));
}
fn test_measured_density_and_distortion()->Bool {return measured()==Ok(true);}
fn test_overlap_budget_exhausted()->Bool {
    return plan(true,pack.Options{..pack.defaults(),maxChecks:2}).fold(fn(q)=>!q.canCommit&&!q.before.complete&&q.error=="comparison-budget",fn(e)=>false);
}
fn test_shared_comparison_budget()->Bool {
    let limits:List<u32>=[1,2,3];
    return limits.map(fn(n)=>plan(false,pack.Options{..pack.defaults(),maxChecks:n}).fold(fn(q)=>q.error,fn(e)=>e))==
        ["comparison-budget","comparison-budget",""];
}
fn strip()->Result<u.Layout,String> {
    let points=[r.zero(),r.point(1f64,0f64,0f64),r.point(1f64,1f64,0f64),r.point(0f64,1f64,0f64),
        r.point(2f64,0f64,0f64),r.point(2f64,1f64,0f64)];
    let ids:List<u32>=[0,1,2,0,2,3,1,4,5,1,5,2];
    let coords=points.map(fn(q)=>uv(q.x/2f64,q.y));
    let m=u.fromTriangles(u.input("strip",points,ids,ids.map(fn(i)=>k.uvAt(coords,i))))?;
    return u.inspect(m,[]);
}
fn split(a:u.Layout)->Bool {
    let result=pack.prepare(a,a.revision,pack.Options{..pack.defaults(),atlas:u.atlas(28,28)});
    return result.fold(fn(q)=>q.canCommit&&q.layout.revision=="1h0-x6malb-hxm7cj"&&
        q.charts.map(fn(c)=>c.faces)==[["f/0","f/1"],["f/2","f/3"]]&&length(q.seams)==1,fn(e)=>false);
}
fn test_bisect_connected_strip()->Bool {return strip().fold(fn(a)=>split(a),fn(e)=>false);}
