module Studio.SceneMeshTexelsTests;
import "../src/scene_mesh_texels.ink" as t;
import "../src/scene_meshes.ink" as s;
import "../src/rig.ink" as r;

// ee23e527 scene-meshes.js. The creation pass applies the material mask,
// while Sprite.update writes edited RGBA directly, including alpha 127.
fn initial()->t.Bake {
    return t.Bake{key:1,binding:t.Binding{cells:11,points:12,uvs:13,triangles:14,triangleCells:15},width:2,height:1,
        cells:[true,true],points:[0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64,0f64,1f64,1f64,0f64],
        triangles:[0,1,2,1,3,2],uvs:[0f64,0f64,1f64,0f64,0f64,1f64,1f64,1f64],triangleCells:[],
        rgba:[203569279,760137471],normal:[2155937791,2155937791],roughness:[100,180],metalness:[10,30],emission:[40,20,10,0,0,0]};
}
fn bound(b:t.Bake)->Result<t.Bound,String> {
    return t.fromObjectTexels(b,t.Options{..t.options("shell"),objectId:"ship",partId:Some("port")});
}
fn tail(a:t.Bound)->List<List<f64>> {return t.semanticLevels(a).drop(1).map(fn(l)=>l.rgba);}
fn updated()->Result<Bool,String> {
    let a=bound(initial())?;
    let data=t.Bake{..initial(),key:2,rgba:[4281492351,760137471]};
    let b=t.updateObjectTexels(a,data)?;
    let c=t.updateObjectTexels(b,data)?;
    return Ok(a.mesh.layer.surface.atlas.image.pixels.at_or(0,9)==0 && c.mesh.layer.surface.atlas.image.pixels.at_or(0,0)==2137207551 &&
        c.mesh.layer.surface.atlas.history.revision==1f64 && s.revision(c.mesh)==0f64 &&
        tail(a)==[[45f64,78f64,198f64,128f64,128f64,128f64,255f64,180f64,0f64,0f64,0f64,30f64]] &&
        tail(c)==[[160f64,70f64,173f64,191f64,128f64,128f64,255f64,158f64,20f64,8f64,3f64,23f64]]);
}
fn test_object_texels_partial_alpha_and_repeated_edit()->Bool {return updated()==Ok(true);}
fn passes()->t.Passes {
    let row=t.Source{kind:"mesh",asset:"shell",object:"ship",part:Some("port"),primitive:0};
    return t.Passes{w:6,h:1,sourceSurface:[0,1,2,0,0,0],sourceTriangle:[0,0,0,1,-1,4],
        surfaceSources:[row,t.Source{..row,primitive:3},t.Source{..row,part:Some("starboard")}]};
}
fn watch()->Result<Bool,String> {
    let a=bound(initial())?;
    let frame=t.objectTexelFrame(a,passes(),Some(a.bake.binding))?;
    let b=bound(t.Bake{..initial(),triangleCells:[1,0],cells:[false,true]})?;
    let direct=t.objectTexelFrame(b,passes(),None)?;
    let foreign=t.Binding{..a.bake.binding,cells:1};
    return Ok(frame.cellAt==[0,1,-1,1,-1,-1] && direct.cellAt==[1,-1,-1,-1,-1,-1] &&
        t.objectTexelFrame(a,passes(),Some(foreign)).fold(fn(v)=>false,fn(e)=>true) &&
        t.updateObjectTexels(a,t.Bake{..initial(),key:2,binding:foreign}).fold(fn(v)=>false,fn(e)=>true));
}
fn test_object_texel_frame_primitive_offset_and_binding()->Bool {return watch()==Ok(true);}
fn publish()->Result<Bool,String> {
    let a=bound(initial())?;
    let data=t.Bake{..initial(),key:2,rgba:[4281492351,760137471]};
    let b=t.updateObjectTexels(a,data)?;
    let first=s.upload(a.mesh,3,0,None)?;
    let next=s.upload(b.mesh,3,0,Some(first.next))?;
    let again=s.upload(b.mesh,3,0,Some(next.next))?;
    return Ok(!next.replace && length(next.geometry)==0 && next.pixels.map(fn(rect)=>rect.width)==[2] && length(again.pixels)==0);
}
fn test_object_edit_only_republishes_texture()->Bool {return publish()==Ok(true);}
fn shaded()->Result<Bool,String> {
    let a=bound(initial())?;
    let data=t.Bake{..initial(),key:2,rgba:[4281492351,760137471]};
    let b=t.updateObjectTexels(a,data)?;
    let view=r.point(0f64,0f64,1f64);
    let expected=r.point(0.8675885131033061f64,0.1979874998201922f64,0.33815775009581356f64);
    let hit=t.colorAt(b,t.semanticLevels(b),0f64,0f64,1f64,view,view);
    return Ok(hit.fold(fn(v)=>r.magnitude(r.sub(v,expected))<1e-12f64,fn(u)=>false));
}
fn test_relight_after_channel_update()->Bool {return shaded()==Ok(true);}
