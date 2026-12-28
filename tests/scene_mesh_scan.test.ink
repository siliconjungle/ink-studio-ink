module Studio.SceneMeshScanTests;
import "../src/scene_mesh_scan.ink" as scan;
import "../src/scene_meshes.ink" as s;
import "../src/scene_mesh.ink" as mesh;
import "../src/rig.ink" as r;

// scene-meshes.js and semantic-texture-mipmaps.js at ee23e527.
fn kite()->Result<scan.Registered,String> {
    let raw=mesh.source([0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64,0f64],[0,1,2]);
    let src=mesh.Mesh{..raw,uvs:[0f64,0f64,1f64,0f64,0f64,1f64]};
    let material=s.Material{id:"silk",color:8405056,width:2,height:1,pixels:[3952827391,1690834175],alphaCutoff:0.5f64};
    let capture=scan.Scan{..scan.scan("silk"),pixels:[169090815,674381000],sourceView:[0f64,0f64,1f64,0f64]};
    return scan.register(s.input("kite",src,[material]),[capture]);
}
fn registered()->Result<Bool,String> {
    let a=kite()?;
    let info=scan.scanMaterial(a,"silk")?;
    return Ok(info.registration=="c91ab414" && info.captured && info.angles==[0.75f64,0.99f64]);
}
fn test_registered_capture_hash()->Bool {return registered()==Ok(true);}
fn edit()->scan.Edit {
    let t=scan.Texel{x:0,y:0,pigment:Some(1193046),roughness:Some(0.25f64),normal:Some(r.point(1f64,2f64,3f64))};
    return scan.Edit{mesh:"kite",material:"silk",registration:"c91ab414",texels:[t]};
}
fn chain(a:scan.Registered)->Bool {
    let bytes=a.chains.map(fn(c)=>scan.semanticLevels(c).map(fn(l)=>l.rgba));
    return bytes==[[[18f64,52f64,86f64,255f64,50f64,50f64,5f64,255f64,
        162f64,196f64,230f64,64f64,128f64,128f64,255f64,166f64,0f64,0f64,0f64,0f64,
        0f64,0f64,0f64,0f64,10f64,20f64,30f64,255f64,40f64,50f64,60f64,200f64],
        [38f64,51f64,61f64,255f64,146f64,164f64,249f64,138f64,0f64,0f64,0f64,0f64,27f64,36f64,46f64,228f64]]];
}
fn painted()->Result<Bool,String> {
    let a=kite()?;
    let live=scan.pose(a,[0f64,0f64,1f64,1f64,0f64,1f64,0f64,1f64,1f64])?;
    let rows=scan.paintMeshes([live],scan.asset([edit()]))?;
    let out=rows.at_or(0,a);
    let info=scan.scanMaterial(out,"silk")?;
    let pigment=s.trianglePigment(out.mesh,0)?;
    return Ok(info.registration=="4dec3cb7" && pigment.color==1193046 && out.mesh.positions==live.mesh.positions &&
        s.revision(out.mesh)==1f64 && out.mesh.layer.surface.normalPixels==[4293313698,0] && chain(out));
}
fn test_edit_tint_pose_and_semantic_levels()->Bool {return painted()==Ok(true);}
fn rejected(a:scan.Registered,edits:List<scan.Edit>)->Bool {
    return scan.paintMeshes([a],scan.asset(edits)).fold(fn(v)=>false,fn(e)=>true);
}
fn invalid()->Result<Bool,String> {
    let a=kite()?;
    let e=edit();
    let rows=scan.paintMeshes([a],scan.asset([e]))?;
    let changed=rows.at_or(0,a);
    let duplicate=scan.Edit{..e,texels:e.texels.concat(e.texels)};
    let old=scan.scanMaterial(a,"silk")?;
    return Ok(old.registration=="c91ab414" && rejected(changed,[e]) && rejected(a,[duplicate]) &&
        rejected(a,[e,e]) && rejected(a,[scan.Edit{..e,mesh:"other"}]) &&
        rejected(a,[scan.Edit{..e,texels:e.texels.map(fn(t)=>scan.Texel{..t,normal:Some(r.zero())})}]));
}
fn test_stale_duplicate_missing_and_invalid_edits()->Bool {return invalid()==Ok(true);}
fn changes()->Result<Bool,String> {
    let a=kite()?;
    let data=scan.asset([edit()]);
    let hidden=scan.layers([a],false,[],Some(data))?;
    let visible=scan.layers([],true,[a],Some(data))?;
    let rows=scan.paintMeshes([a],data)?;
    return Ok(length(hidden)==0 && visible.map(fn(l)=>l.draw.surface.normalPixels)==[[4293313698,0]] &&
        visible.map(fn(l)=>l.chains.map(fn(c)=>c.info.registration))==[["4dec3cb7"]] && transfers(a,rows.at_or(0,a))==Ok(true));
}
fn transfers(a:scan.Registered,b:scan.Registered)->Result<Bool,String> {
    let first=scan.upload(a,9,0,None)?;
    let replacement=scan.upload(b,9,0,Some(first.next))?;
    let repeat=scan.upload(b,9,0,Some(replacement.next))?;
    return Ok(first.plan.replace && replacement.plan.replace && length(replacement.chains)==1 &&
        !repeat.plan.replace && length(repeat.chains)==0 && length(repeat.plan.pixels)==0);
}
fn test_scan_layers_and_upload_invalidation()->Bool {return changes()==Ok(true);}
fn light(c:scan.Chain,f:scan.Frame)->Bool {
    let view=r.point(0f64,0f64,1f64);
    let sample=scan.sample(scan.semanticLevels(c),0f64,0f64,1f64);
    let expected=r.point(0.05003777590658671f64,0.12936231726402556f64,0.21211499292794717f64);
    return sample.fold(fn(v)=>v.visible&&v.roughness==0.25098039215686274f64 &&
        r.magnitude(r.sub(scan.shade(f,c.info,v,view,view,r.zero()),expected))<1e-12f64,fn(u)=>false);
}
fn lighting()->Result<Bool,String> {
    let a=kite()?;
    let rows=scan.paintMeshes([a],scan.asset([edit()]))?;
    let f=scan.scanFrame(false,0.7f64)?;
    let item=rows.at_or(0,a);
    return Ok(item.chains.map(fn(c)=>light(c,f))==[true] &&
        scan.scanFrame(true,1.01f64).fold(fn(v)=>false,fn(e)=>true));
}
fn test_scan_frame_shades_edited_capture()->Bool {return lighting()==Ok(true);}
