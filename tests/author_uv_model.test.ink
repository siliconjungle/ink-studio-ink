module Studio.AuthorUVModelTests;
import "../src/portauthor_uv.ink" as u;
import "../src/portauthor_uv_model.ink" as model;
import "../src/portauthor_topology.ink" as t;
import "../src/portmesh_core.ink" as k;
import "../src/rig.ink" as r;
import "../src/portauthor_uv_readability.ink" as read;

fn uv(x:f64,y:f64)->k.UV {return k.UV{x:x,y:y};}
fn panel()->Result<model.Model,String> {
    let points=[r.zero(),r.point(2f64,0f64,0f64),r.point(2f64,1f64,0f64),r.point(0f64,1f64,0f64)];
    let a=uv(0f64,0f64);
    let b=uv(1f64,1f64);
    let m=u.fromTriangles(u.input("panel",points,[0,1,2,0,2,3],[a,uv(1f64,0f64),b,a,b,uv(0f64,1f64)]))?;
    let layout=u.inspect(m,[])?;
    return model.toSceneMesh(layout,"panel","tile",None,[]);
}
fn frame()->model.Frame {
    let slot=model.Slot{kind:"mesh",asset:"panel",object:"tile",part:None,primitive:0};
    let weights=[r.point(0.5f64,0.5f64,0f64),r.point(0.25f64,0.75f64,0f64),r.point(0.5f64,0.25f64,0.25f64),r.point(0.25f64,0.5f64,0.25f64)];
    return model.Frame{width:2,height:2,sources:[slot],surface:[0,0,0,0],triangle:[0,0,0,0],weights:weights};
}
fn provenance()->Result<Bool,String> {
    let a=panel()?;
    let tri=model.triangulate(a.layout)?;
    return Ok(model.sourceDocument(a).id=="panel"&&model.sourceVertex(a,3)==Some("v/3")&&model.sourceVertex(a,4)==None&&
        model.triangleSource(a,1)==Some(u.Triangle{face:"f/1",corners:["c/1/0","c/1/1","c/1/2"]})&&model.triangleSource(a,2)==None&&
        tri.source.tri==[0,1,2,0,2,3]&&a.mesh.layer.featureFaces==["f/0","f/1"]);
}
fn test_triangle_sources()->Bool {return provenance()==Ok(true);}
fn pick()->Result<Bool,String> {
    let a=panel()?;
    let picked=model.pickModel(a,frame(),0,1,"edges")?;
    return Ok(picked.selection.ids==[t.edgeId("v/0","v/2")]&&picked.selection.faces==["f/0","f/1"]&&
        picked.uv==Some(uv(0.5f64,0.25f64))&&picked.triangle==Some(0));
}
fn test_barycentric_model_pick()->Bool {return pick()==Ok(true);}
fn faceMap()->Result<Bool,String> {
    let a=panel()?;
    let other=model.Slot{kind:"mesh",asset:"panel",object:"tile",part:Some("lid"),primitive:0};
    let f=model.Frame{..frame(),sources:frame().sources.concat([other]),surface:[0,1,0,0],triangle:[1,1,0,5]};
    let result=model.modelFaces(a,f)?;
    let missed=model.pickModel(a,f,1,0,"faces")?;
    let expected:List<i32>=[0,-1,1,-1];
    return Ok(result.faceAt==expected&&result.faces==["f/1","f/0"]&&length(missed.selection.ids)==0&&missed.uv==None);
}
fn test_first_visible_face_and_foreign_part()->Bool {return faceMap()==Ok(true);}
fn labels()->Result<Bool,String> {
    let a=panel()?;
    let atlas=read.Size{width:8,height:16};
    let visible=read.Feature{id:"label",faces:["f/0"],minPixels:Some(read.Size{width:2,height:2}),minTexelsPerPixel:Some(2f64)};
    let absent=read.Feature{..visible,id:"hidden",faces:["f/1"]};
    let small=read.Feature{..visible,id:"fine",minTexelsPerPixel:Some(2.01f64)};
    let result=read.readability(a,frame(),atlas,[visible,absent,small])?;
    let rows=result.features;
    return Ok(rows.map(fn(row)=>row.ready)==[true,false,false]&&rows.map(fn(row)=>row.pixels)==[4,0,4]&&
        rows.map(fn(row)=>row.samples)==[4,0,4]&&rows.map(fn(row)=>row.p10)==[Some(2f64),None,Some(2f64)]&&
        rows.map(fn(row)=>row.p50)==[Some(2f64),None,Some(2f64)]);
}
fn test_feature_resolution_at_texel_threshold()->Bool {return labels()==Ok(true);}
