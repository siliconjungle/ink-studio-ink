module Studio.SceneMeshesTests;
import "../src/scene_meshes.ink" as s;
import "../src/scene_mesh.ink" as mesh;
import "../src/sprite_surface.ink" as sprite;
import "../src/portmesh_core.ink" as core;
import "../src/geometry_interchange.ink" as io;
import "../src/rig.ink" as r;

// Pinned scene-meshes.js ee23e527. Face zero uses the tallest tile B,
// which packs first but draws after A. The bake layout transposes U and V.
fn fixture()->s.Input {
    let raw=mesh.source([0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64,0f64,1f64,1f64,0f64],[0,1,2,2,1,3]);
    let src=mesh.Mesh{..raw,tmat:[1,0],uvs:[0f64,0f64,1f64,0f64,0f64,1f64,1f64,1f64],
        normals:[1f64,0f64,1f64,0f64,0f64,1f64,0f64,0f64,1f64,0f64,1f64,0f64]};
    let b=s.Material{id:"B",width:2,height:2,pixels:[388842495,574115583,0,0],color:16777215,alphaCutoff:0.5f64};
    let a=s.input("M",src,[s.solid("A",4469538),b]);
    return s.Input{..a,layouts:[s.Layout{set:2,uvs:[0f64,0f64,0f64,1f64,1f64,0f64,1f64,1f64]}],
        bindings:[io.Binding{name:"bake",layout:2}]};
}
fn draw()->Result<Bool,String> {
    let m=s.create(fixture())?;
    let a=s.layer(m).surface;
    let p=s.trianglePigment(m,0)?;
    let q=s.trianglePigment(m,1)?;
    return Ok(a.atlas.image.width==2 && a.atlas.image.height==3 && p.color==1518915 && p.material=="B" &&
        q.color==4469538 && q.material=="A" && s.sourceTriangle(m,0)==Some(1) && s.sourceTriangle(m,1)==Some(0) &&
        s.sourceTriangle(m,2)==None && a.vertices.map(fn(x)=>f64_from_f32(x))==[
            0f64,1f64,0f64,0.5f64,2.5f64,1f64,0f64,0f64,0.5f64,2.5f64,1f64,1f64,0f64,0.5f64,2.5f64,
            0f64,0f64,0f64,0.5f64,0.5f64,1f64,0f64,0f64,1.5f64,0.5f64,0f64,1f64,0f64,0.5f64,1.5f64]);
}
fn test_material_shelves_and_draw_order()->Bool {return draw()==Ok(true);}
fn channels()->Result<Bool,String> {
    let m=s.create(fixture())?;
    let w=r.point(0.2f64,0.3f64,0.5f64);
    let pigment=s.channelUV(m,0,w,"pigment")?;
    let mask=s.channelUV(m,0,w,"mask/test")?;
    let numeric=s.layoutUV(m,0,w,2)?;
    return Ok(pigment.uvSet==0 && pigment.uv==core.UV{x:0.3f64,y:0.5f64} && mask==numeric &&
        mask.uvSet==2 && mask.uv==core.UV{x:0.5f64,y:0.3f64} &&
        s.channelUV(m,0,w,"mask/Bad").fold(fn(c)=>false,fn(e)=>true) &&
        s.channelUV(m,0,r.zero(),"normal").fold(fn(c)=>false,fn(e)=>true) &&
        s.layoutUV(m,0,w,1).fold(fn(c)=>false,fn(e)=>true));
}
fn test_channel_uv_mask_inherits_bake()->Bool {return channels()==Ok(true);}
fn bones()->List<f64> {
    return [1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,
            1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64,0f64,0f64,3f64];
}
fn bind(m:s.SceneMesh)->Result<s.Skin,String> {
    return s.skin(m,[s.rigid(0),[s.Influence{bone:0,weight:0.25f64},s.Influence{bone:1,weight:0.5f64}],s.rigid(0),s.rigid(1)]);
}
fn deformed()->Result<Bool,String> {
    let m=s.create(fixture())?;
    let rig=bind(m)?;
    let moved=s.poseSkin(rig,bones(),None)?;
    let again=s.poseSkin(moved,bones(),None)?;
    let live=moved.mesh;
    let n=s.layer(live).cornerNormals;
    return Ok(s.revision(m)==0f64 && s.revision(live)==1f64 && s.revision(again.mesh)==2f64 &&
        live.positions==[0f64,0f64,0f64,1f64,0f64,2f64,0f64,1f64,0f64,1f64,1f64,3f64] &&
        live.positions==again.mesh.positions && s.bounds(live).max==r.point(1f64,1f64,3f64) &&
        s.bounds(m).max.z==0f64 && live.layer.surface.geometry.revision==1f64 &&
        n.take(3)==[-0.9045340418815613f64,-0.30151134729385376f64,0.30151134729385376f64] &&
        n.drop(9).take(3)==[-0.6339223980903625f64,0f64,0.7733966708183289f64]);
}
fn test_skin_pose_rest_normals_and_revision()->Bool {return deformed()==Ok(true);}
fn fork()->Result<Bool,String> {
    let m=s.create(fixture())?;
    let moved=s.pose(m,m.rest)?;
    let blank=buffer_fill(12,0f64).freeze();
    let copy=s.withPose(moved,blank,"copy","other")?;
    let rows=s.layers([moved],true,[copy])?;
    let off=s.listMeshes([moved],false,[moved])?;
    return Ok(length(rows)==2 && length(off)==0 && s.revision(copy)==2f64 && s.revision(moved)==1f64 &&
        copy.layer.objectId=="other" && copy.layer.sceneMeshId=="copy" && copy.layer.surface.atlas.image==m.layer.surface.atlas.image &&
        length(copy.layer.surface.geometry.changes)==1 && copy.layer.cornerNormals==buffer_fill(18,0f64).freeze() &&
        s.listMeshes([m],true,[moved]).fold(fn(v)=>false,fn(e)=>true) &&
        s.listMeshes(buffer_fill(33,m).freeze(),true,[]).fold(fn(v)=>false,fn(e)=>true));
}
fn test_pose_fork_and_scene_identity()->Bool {return fork()==Ok(true);}
fn onSurface(m:s.SceneMesh,a:s.Anchor)->Bool {
    let p=r.point(0.3f64,0.2f64,0.6f64);
    let n=r.point(-0.8944271909999159f64,0f64,0.4472135954999579f64);
    return s.sampleProjection(m,a.root).fold(fn(hit)=>hit.p==p && r.magnitude(r.sub(hit.n,n))<1e-15f64,fn(u)=>false) &&
        s.sample(m,a).fold(fn(hit)=>hit.p==p && r.magnitude(r.sub(hit.n,n))<1e-15f64 &&
            r.magnitude(r.sub(hit.tangent,r.point(0f64,1f64,0f64)))==0f64 &&
            r.magnitude(r.sub(hit.bitangent,r.point(1f64,0f64,2f64)))==0f64 &&
            hit.triangle==0 && hit.weights==r.point(0.49999999999999994f64,0.3f64,0.2f64),fn(u)=>false);
}
fn roots()->Result<Bool,String> {
    let m=s.create(fixture())?;
    let chart=s.uvAnchors(m,"mask/test")?;
    let root=s.bind(chart,core.UV{x:0.2f64,y:0.3f64},Some(0))?;
    let rig=bind(m)?;
    let posed=s.poseSkin(rig,bones(),None)?;
    return rootCases(m,posed.mesh,chart,root);
}
fn rootCases(m:s.SceneMesh,live:s.SceneMesh,chart:s.Chart,root:Option<s.Anchor>)->Result<Bool,String> {
    let edge=s.bind(chart,core.UV{x:0.5f64,y:0.5f64},None)?;
    let outside=s.bind(chart,core.UV{x:2f64,y:1f64},None)?;
    let collapsed=s.pose(m,buffer_fill(12,0f64).freeze())?;
    return Ok(root.fold(fn(a)=>onSurface(live,a) && s.sample(collapsed,a)==None &&
        s.sampleProjection(collapsed,a.root)==None,fn(u)=>false) && outside==None &&
        edge.fold(fn(a)=>a.triangle==0,fn(u)=>false));
}
fn test_uv_anchors_follow_skin_and_reject_collapsed_faces()->Bool {return roots()==Ok(true);}
fn brush()->Result<Bool,String> {
    let m=s.create(fixture())?;
    let chart=s.uvAnchors(m,"pigment")?;
    let rect=s.Rect{min:core.UV{x:0.25f64,y:0.25f64},max:core.UV{x:0.75f64,y:0.75f64}};
    let live=s.pose(m,buffer_fill(12,0f64).freeze())?;
    let filter=s.unrestricted();
    let b=s.clipUV(live,chart,rect,filter)?;
    let face=s.Filter{..filter,material:Some("B"),face:Some("right"),featureFaces:["left","right"]};
    let cropped=s.clipUV(live,chart,rect,face)?;
    return Ok(b.triangles==[0,1,2,3,4,5] && cropped.points==b.points.take(9) && cropped.triangles==[0,1,2] &&
        b.points==[0.75f64,0.25f64,0f64,0.25f64,0.75f64,0f64,0.25f64,0.25f64,0f64,
            0.25f64,0.75f64,0f64,0.75f64,0.25f64,0f64,0.75f64,0.75f64,0f64] &&
        b.uvs==[1f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64,1f64,0f64,1f64,1f64] &&
        b.anchors.take(2).drop(1)==[s.Root{vertices:[0,1,2],weights:r.point(0f64,0.25f64,0.75f64)}] &&
        s.clipUV(live,chart,rect,s.Filter{..face,face:Some("bad")}).fold(fn(v)=>false,fn(e)=>true));
}
fn test_clip_uv_rest_vertices_and_retained_faces()->Bool {return brush()==Ok(true);}
fn rejected()->Result<Bool,String> {
    let a=fixture();
    let m=s.create(a)?;
    let rig=bind(m)?;
    let zero=[s.Influence{bone:0,weight:0f64}];
    let custom=s.poseSkin(rig,bones(),Some(buffer_fill(12,0f64).freeze()))?;
    return Ok(custom.mesh.positions==[0f64,0f64,0f64,0f64,0f64,2f64,0f64,0f64,0f64,0f64,0f64,3f64] &&
        s.skin(m,[zero,zero,zero,zero]).fold(fn(v)=>false,fn(e)=>true) &&
        s.poseSkin(rig,bones().take(12),None).fold(fn(v)=>false,fn(e)=>true) &&
        s.poseSkin(rig,bones(),Some([])).fold(fn(v)=>false,fn(e)=>true) &&
        s.withPose(m,m.rest," ","valid").fold(fn(v)=>false,fn(e)=>true) &&
        s.pose(m,m.rest.take(9)).fold(fn(v)=>false,fn(e)=>true) &&
        s.create(s.Input{..a,layouts:[]}).fold(fn(v)=>false,fn(e)=>true));
}
fn test_shape_override_and_invalid_skin_inputs()->Bool {return rejected()==Ok(true);}
fn wrapped()->Result<Bool,String> {
    let m=s.create(fixture())?;
    let rule=s.Wrap{rect:sprite.whole(2,2),u:2,v:3,repeats:core.UV{x:2f64,y:1f64},offset:core.UV{x:0f64,y:0f64}};
    let live=s.bindTileWraps(m,[rule],[Some(0),Some(0)])?;
    let retained=s.bindTileWraps(live,[],[None,None])?;
    let pigment=s.trianglePigment(retained,0)?;
    let plain=s.trianglePigment(retained,1)?;
    let u=s.Axis{start:0f64,size:2f64,scale:4f64,phase:0f64,mode:2};
    let v=s.Axis{..u,scale:2f64,mode:3};
    return Ok(pigment.color==2242638 && pigment.material=="B" && plain.color==4469538 &&
        retained.layer.tileWraps==[s.Range{first:3,end:6,mapping:s.Mapping{u:u,v:v}}]);
}
fn test_wrapped_triangle_pigment_and_region_fit()->Bool {return wrapped()==Ok(true);}
