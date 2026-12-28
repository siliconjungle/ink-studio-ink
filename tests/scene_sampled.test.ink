module Studio.SceneSampledTests;
import "../src/scene_sampled.ink" as s;
import "../src/scene_trace.ink" as t;
import "../src/geometry_sampled.ink" as grid;
import "../src/geometry_math.ink" as m;
import "../src/scene_mesh.ink" as mesh;
import "../src/rig.ink" as r;
// ee23e527e767bd90a47edc8a817c6774dbfd7a83, P.geometry.sampledSDF ->
// sdf.render, with and without 8x8 projected surface bounds.
fn hash(values:List<u32>)->u32 {
    let seed:u32=2166136261;
    return foldl(values,seed,fn(x)=>fn(h)=>(h^x)*16777619);
}
fn digest(values:List<f64>)->u32 {return hash(values.map(fn(x)=>f32_bits(f32_from_f64(x))));}
fn ball()->Result<s.Field,String> {
    let shape=grid.index(9,9,9);
    let points=grid.seq(729).map(fn(i)=>grid.point(grid.coordinate(shape,i)));
    let data=points.map(fn(p)=>(m.dist(p,r.point(4f64,4f64,4f64))-2.5f64)/4f64);
    return s.sampledSDF(r.point(-1f64,-1f64,-1f64),r.point(0.25f64,0.25f64,0.25f64),shape,data);
}
fn check(w:u32,h:u32,hits:u32,rays:u32,rgba:u32,depth:u32,pos:u32,n:u32)->Result<Bool,String> {
    let field=ball()?;
    let frame=t.renderSampled(field,None,t.Options{..t.options(),width:w,height:h})?;
    return Ok(frame.hits==hits&&frame.sampledRays==rays&&frame.queries==0&&
        hash(frame.value.data.map(fn(v)=>m.unsigned(v)))==rgba&&digest(frame.depth)==depth&&
        digest(mesh.flatten(frame.position))==pos&&digest(mesh.flatten(frame.normal))==n);
}
fn test_small()->Bool {return check(9,7,1,64,4153678020,1120631205,858742558,3834566772)==Ok(true);}
fn test_projected()->Bool {return check(32,32,60,296,234777614,1692233936,4111266322,1012927435)==Ok(true);}
fn cast()->Result<Bool,String> {
    let field=ball()?;
    let hit=s.raycast(field,r.point(0f64,0f64,2f64),r.point(0f64,0f64,-3f64),10f64)?;
    return Ok(s.sample(field,r.zero())== -0.625f64&&hit.fold(fn(h)=>h.distance==1.3750000000291038f64&&h.point.z==0.6249999999708962f64,fn(u)=>false));
}
fn test_raycast()->Bool {return cast()==Ok(true);}
