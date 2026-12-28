module Studio.SceneFacetsTests;
import "../src/scene_facets.ink" as a;
import "../src/scene_shapes.ink" as s;
import "../src/rig.ink" as r;
// ee23e527e767bd90a47edc8a817c6774dbfd7a83, par-geometry operations
// sdf.primitive sphere -> sdf.voxels -> voxels.mesh, and sdf.facets.
fn hash(values:List<u32>)->u32 {
    let seed:u32=2166136261;
    return foldl(values,seed,fn(x)=>fn(h)=>(h^x)*16777619);
}
fn digest(values:List<f64>)->u32 {return hash(values.map(fn(x)=>f32_bits(f32_from_f64(x))));}
fn sample(v:Bool)->a.Sampling {return a.Sampling{..a.sampling(v),size:r.point(0.4f64,0.4f64,0.4f64)};}
fn check(mode:String,count:u32,n:u32,pos:u32,tri:u32,ids:u32)->Result<Bool,String> {
    let f=s.shape("sphere",s.defaults())?;
    let p=a.voxels(f,a.Blocks{..a.blocks(),sampling:sample(true),mode:mode})?;
    let m=a.voxelMesh(p,a.Paint{..a.paint(),grouping:"block"})?;
    return Ok(p.cells==64&&p.samples==64&&length(p.blocks)==count&&length(p.faces)==n&&
        digest(m.pos)==pos&&hash(m.tri)==tri&&hash(m.tmat)==ids);
}
fn test_cubes()->Bool {return check("cubes",32,72,2219082261,2649270021,3132854081)==Ok(true);}
fn test_columns()->Bool {return check("columns",12,56,2181342509,3883534213,1223487761)==Ok(true);}
fn test_slabs()->Bool {return check("slabs",8,42,3497680325,1696260581,1857949463)==Ok(true);}
fn test_relief()->Bool {return check("relief",12,56,3720982173,3883534213,40698313)==Ok(true);}
fn dual(method:String,pos:u32,tri:u32,ids:u32)->Result<Bool,String> {
    let f=s.shape("sphere",s.defaults())?;
    let p=a.facets(f,a.Options{..a.options(),sampling:sample(false),method:method})?;
    let m=a.toMesh(p,a.paint())?;
    return Ok(length(p.vertices)==56&&length(p.facets)==108&&digest(m.pos)==pos&&hash(m.tri)==tri&&hash(m.tmat)==ids);
}
fn test_surface_nets()->Bool {return dual("surfaceNets",669468405,236505061,428655535)==Ok(true);}
fn test_dual_contour()->Bool {return dual("dualContour",2602218965,2390530357,4069969185)==Ok(true);}

fn rotated(v:Bool)->a.Sampling {
    return a.Sampling{..a.sampling(v),size:r.point(0.35f64,0.45f64,0.28f64),orientation:r.point(0.17f64,0.21f64,0.04f64),
        origin:Some(r.point(0.09f64,0.02f64,-0.1f64))};
}
fn oriented()->Result<Bool,String> {
    let f=s.shape("sphere",s.defaults())?;
    let v=a.voxels(f,a.Blocks{..a.blocks(),sampling:rotated(true),mode:"columns",axis:2,gap:0.04f64})?;
    let p=a.Paint{..a.paint(),variation:0.16f64,seed:19};
    let m=a.voxelMesh(v,p)?;
    return Ok(v.samples==65&&v.cells==192&&length(v.blocks)==10&&length(v.faces)==60&&v.splats==120&&
        digest(m.pos)==3086128740&&hash(m.tri)==3559351109&&hash(m.tmat)==3357562041);
}
fn spatial()->Result<Bool,String> {
    let f=s.shape("sphere",s.defaults())?;
    let a1=a.facets(f,a.Options{..a.options(),sampling:rotated(false)})?;
    let m=a.toMesh(a1,a.Paint{..a.paint(),grouping:"spatial",variation:0.16f64,seed:19})?;
    return Ok(a1.samples==955&&a1.cells==192&&a1.activeCells==82&&length(a1.facets)==160&&
        digest(m.pos)==3307360129&&hash(m.tri)==3349918437&&hash(m.tmat)==1376161972);
}
fn test_oriented_gapped_columns()->Bool {return oriented()==Ok(true);}
fn test_oriented_spatial_groups()->Bool {return spatial()==Ok(true);}
