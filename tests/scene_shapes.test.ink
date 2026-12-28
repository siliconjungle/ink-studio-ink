module Studio.SceneShapesTests;
import "../src/scene_shapes.ink" as a;
import "../src/scene_mesh.ink" as m;
import "../src/rig.ink" as r;
import "../src/geometry_spatial.ink" as space;
import "../src/geometry_planes.ink" as planes;

// Pinned Studio ee23e527e767bd90a47edc8a817c6774dbfd7a83, sceneGraph
// shape('cylinder',{length:2,radius:1}) minus a capsule on its axis.
// Compare all Float32 and index words in the original traversal order.
fn hash(values:List<u32>)->u32 {
    let seed:u32=2166136261;
    return foldl(values,seed,fn(x)=>fn(h)=>(h^x)*16777619);
}
fn digest(values:List<f64>)->u32 {return hash(values.map(fn(x)=>f32_bits(f32_from_f64(x))));}
fn cylinder()->Result<a.Field,String> {return a.shape("cylinder",a.Shape{..a.defaults(),height:2f64,radius:1f64});}
fn bore()->Result<a.Field,String> {
    let body=cylinder()?;
    let cut=a.shape("capsule",a.Shape{..a.defaults(),height:2f64,radius:0.4f64})?;
    return a.combineSDF([body,cut],"subtract");
}
fn surface(f:a.Field,positions:u32,normals:u32)->Result<Bool,String> {
    let s=a.sdfMesh(f,a.Options{..a.options(),resolution:0.7f64})?;
    let data=s.mesh;
    let stream=m.toStream(data)?;
    let flat=m.fromStream(stream,false)?;
    return Ok(s.sampling.cells==27 && length(data.pos)==222 && length(data.tri)==432 &&
        digest(data.pos)==positions && hash(data.tri)==3959094628 && hash(data.tmat)==1918644997 &&
        digest(flat.normals)==normals && digest(flat.uvs)==206622021);
}
fn test_cylinder()->Bool {
    return cylinder().fold(fn(f)=>surface(f,3939445521,2766662593)==Ok(true),fn(e)=>false);
}
fn test_capsule_difference()->Bool {
    return bore().fold(fn(f)=>surface(f,2568113705,3716157989)==Ok(true),fn(e)=>false);
}

fn sculpt(kind:String,ph:u32,ih:u32)->Result<Bool,String> {
    let f=a.shape(kind,a.Shape{..a.defaults(),round:0.2f64,major:0.5f64,minor:0.35f64})?;
    let out=a.sdfMesh(f,a.Options{..a.options(),resolution:0.55f64})?;
    return Ok(digest(out.mesh.pos)==ph && hash(out.mesh.tri)==ih);
}
fn test_held_ball()->Bool {return sculpt("sphere",570262823,3959094628)==Ok(true);}
fn test_held_torus()->Bool {return sculpt("torus",4207369819,1438653530)==Ok(true);}
fn test_held_round_box()->Bool {return sculpt("box",3398887873,3959094628)==Ok(true);}
fn repeated()->Result<Bool,String> {
    let o=a.Shape{..a.defaults(),height:1.2f64,radius:0.6f64,rotation:r.point(0f64,0f64,0.5f64),center:r.point(1f64,2f64,3f64)};
    let base=a.shape("cylinder",o)?;
    let copies=a.repeatSDF(base,2,1,1,r.point(3f64,1f64,1f64),r.zero(),"copy")?;
    let hit=a.sample(copies,r.point(2.5f64,2f64,3f64));
    let out=a.sdfMesh(copies,a.Options{..a.options(),resolution:0.65f64})?;
    return Ok(hit.paint.objectId=="copy/1/0/0" && hit.value< -0.59999999999999f64 &&
        copies.bounds.min.z==2.3988f64 && digest(out.mesh.pos)==1343200605 && hash(out.mesh.tri)==1297946679);
}
fn test_rotated_repeated_labels()->Bool {return repeated()==Ok(true);}
fn limits()->Result<Bool,String> {
    let f=cylinder()?;
    let twin=a.transformSDF(f,space.local(r.point(4f64,0f64,0f64),r.zero(),r.point(1f64,1f64,1f64)))?;
    let empty=a.combineSDF([f,twin],"intersection")?;
    let pair=a.symmetrySDF(f,"x",2f64)?;
    let opt=a.Options{..a.options(),resolution:0.7f64};
    return Ok(empty.bounds==pair.bounds && a.sample(pair,r.point(4f64,0f64,0f64)).value<0f64 &&
        a.sdfMesh(empty,opt)==Err("No zero surface found within the supplied bounds") &&
        a.sdfMesh(f,a.Options{..opt,maxTriangles:Some(143)})==Err("Implicit mesh exceeds its triangle budget"));
}
fn test_disjoint_intersection_and_limits()->Bool {return limits()==Ok(true);}

fn tagged()->Result<Bool,String> {
    let body=cylinder()?;
    let tool=a.shape("capsule",a.Shape{..a.defaults(),height:2f64,radius:0.4f64})?;
    let outer=a.tagSDF(body,"body","stone",0)?;
    let inner=a.tagSDF(tool,"tool","gold",0)?;
    let f=a.combineSDF([outer,inner],"subtract")?;
    let cut=a.sample(f,r.point(0.4f64,0f64,0f64)).paint;
    let wall=a.sample(f,r.point(1f64,0f64,0f64)).paint;
    return Ok(cut.objectId=="body" && cut.materialId=="gold" && wall.objectId=="body" && wall.materialId=="stone");
}
fn test_cut_material_retains_body_identity()->Bool {
    return tagged()==Ok(true) && !a.validId(" copy",92) && !a.validId("copy　",92) && a.validId("水🌊",3) && !a.validId("水🌊",2);
}

// Full public sceneGraph chain and kb-mesh.js OBJ bytes, including the
// two separate default slots on either side of the new cap material.
fn assembled()->Result<m.Mesh,String> {
    let f=a.shape("sphere",a.defaults())?;
    let data=a.sdfMesh(f,a.Options{..a.options(),resolution:0.8f64})?;
    let pose=space.local(r.point(0.25f64,0f64,0f64),r.zero(),r.point(-1f64,0.5f64,2f64));
    let moved=m.transform(data.mesh,pose)?;
    let plane=planes.Plane{normal:r.point(1f64,0f64,0f64),offset:0.25f64,id:0};
    let cut=m.clip(moved,[plane],Some(m.capColor()))?;
    let base=m.box(r.point(0f64,-1f64,0f64),r.point(0.5f64,0.5f64,0.5f64),m.tint())?;
    return m.merge([cut,base]);
}
fn exportCheck()->Result<Bool,String> {
    let data=assembled()?;
    let obj=m.toObj(data)?;
    let seed:u32=2166136261;
    let checksum=repeat_until(string_byte_len(obj),seed,fn(h)=>false,fn(i)=>fn(h)=>(h^a.byte(obj,i))*16777619);
    return Ok(length(data.pos)==186 && length(data.tri)==90 && digest(data.pos)==1485672241 &&
        hash(data.tri)==2903950378 && hash(data.tmat)==3352769595 && digest(data.normals)==549479694 &&
        digest(data.uvs)==440041405 && string_byte_len(obj)==1444 && checksum==955960946);
}
fn test_sphere_to_clipped_assembly_obj()->Bool {return exportCheck()==Ok(true);}

// p06-implicit-meshing.js. Missing grid corners exclude cells. Missing
// midpoint samples instead restore the original linear edge crossing.
fn scalar(p:r.Point,n:u32)->Option<f64> {
    if (n==1&&p.x== -1f64)||(n==2&&p.x==0.5f64) {return None;}
    return Some(r.dot(p,p)-0.6f64);
}
fn cube()->space.Box {return space.Box{min:r.point(-1f64,-1f64,-1f64),max:r.point(1f64,1f64,1f64)};}
fn extract(n:u32,allow:Bool)->Result<a.Triangles,String> {
    let cfg=a.Sampling{..a.sampling(),resolution:1f64,maxCells:8,edgeRefinements:n,allowMissing:allow};
    return a.implicitSurface(fn(p)=>scalar(p,n),cube(),cfg);
}
fn checkEdges(n:u32,pos:u32,normal:u32)->Bool {
    return extract(n,true).fold(fn(out)=>digest(m.flatten(out.positions))==pos&&digest(m.flatten(out.normals))==normal,fn(e)=>false);
}
fn test_refined_edges_and_linear_baseline()->Bool {
    return checkEdges(0,2208538425,1409896197)&&checkEdges(4,1992563621,3942745673);
}
fn test_missing_samples()->Bool {
    return checkEdges(1,3900350005,1103690533)&&checkEdges(2,430975315,2253863613)&&
        extract(2,false)==Err("Implicit mesh field must return finite values")&&
        extract(13,true)==Err("Implicit mesh extent and sampling budget exceed supported limits");
}

fn iso(mode:String,budget:u32)->Result<a.Triangles,String> {
    let cfg=a.Iso{..a.isoOptions(),resolution:Some(1f64),inside:mode,level:0.6f64,maxTriangles:budget,edgeRefinements:4};
    return a.isosurface(fn(p)=>Some(r.dot(p,p)),cube(),cfg);
}
fn oriented()->Result<Bool,String> {
    let hi=iso("above",24)?;
    let lo=iso("below",24)?;
    let mesh=a.fromImplicit(hi,m.tint())?;
    let first=r.point(0.1746874749660492f64,0.8909061551094055f64,0.419249951839447f64);
    return Ok(digest(mesh.pos)==510925733 && digest(mesh.normals)==3942745673 && length(mesh.uvs)==144 &&
        hi.normals.at_or(0,r.zero())==first && lo.normals.at_or(0,r.zero())==r.scale(first,-1f64));
}
fn test_field_view_winding_and_triangle_budget()->Bool {
    return oriented()==Ok(true) && iso("above",23)==Err("Implicit mesh exceeds its triangle budget");
}
