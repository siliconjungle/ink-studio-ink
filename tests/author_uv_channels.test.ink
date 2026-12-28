module Studio.AuthorUVChannelsTests;
import "../src/portauthor_uv_channels.ink" as chan;
import "../src/portauthor_uv_model.ink" as model;
import "../src/scene_meshes.ink" as scene;
import "../src/portauthor_uv_pack.ink" as pack;
import "../src/portauthor_uv.ink" as u;
import "../src/portauthor_uv_edit.ink" as edit;
import "../src/portmesh_core.ink" as k;
import "../src/rig.ink" as r;
fn uv(x:f64,y:f64)->k.UV {return k.UV{x:x,y:y};}
fn panel()->Result<chan.Document,String> {
    let points=[r.zero(),r.point(2f64,0f64,0f64),r.point(2f64,1f64,0f64),r.point(0f64,1f64,0f64)];
    let a=uv(0f64,0f64);
    let b=uv(1f64,1f64);
    let input=u.input("panel",points,[0,1,2,0,2,3],[a,uv(1f64,0f64),b,a,b,uv(0f64,1f64)]);
    let layer=chan.Alternate{set:2,values:[a,uv(1f64,0f64),b,uv(0.5f64,0f64),b,uv(0f64,1f64)],cuts:[[0,2]]};
    let colors:List<List<f64>>=[[],[],[],[1f64,0f64,0f64,0.5f64],[0f64,1f64,0f64,0.5f64],[0f64,0f64,1f64,0.5f64]];
    return chan.fromTriangles(input,[layer],[chan.Binding{channel:"pigment",set:0},chan.Binding{channel:"bake",set:2}],colors);
}
fn check(doc:chan.Document)->Bool {
    return doc.revision=="ve-14i9gai-ub3p1i"&&chan.resolve(doc,"mask/paint")==Ok(2)&&chan.resolve(doc,"decal")==Ok(0)&&
        length(doc.base.islands)==1&&chan.inspect(doc,2).fold(fn(q)=>length(q.islands)==2,fn(e)=>false);
}
fn test_bound_sets_and_tint_revision()->Bool {return panel().fold(fn(doc)=>check(doc),fn(e)=>false);}
fn changed(doc:chan.Document)->Result<Bool,String> {
    if chan.resolve(doc,"normal")!=Ok(2) {return Ok(false);}
    let move=edit.Action.Move(edit.Transform{..edit.transform(),scale:uv(0.5f64,0.5f64)});
    let next=chan.apply(doc,2,doc.revision,[edit.operation("islands",["f/0"],move)])?;
    return Ok(next.revision=="vw-1ytnhr6-11lt9y"&&next.base.mesh==doc.base.mesh&&next.tints==doc.tints);
}
fn test_bound_edit_preserves_primary_and_tints()->Bool {return panel().fold(fn(doc)=>changed(doc)==Ok(true),fn(e)=>false);}
fn streams(doc:chan.Document)->Result<Bool,String> {
    let out=model.sceneChannels(doc,"panel","tile",None,[])?;
    let sampled=scene.channelUV(out.mesh,1,r.point(1f64,0f64,0f64),"normal")?;
    let pigment=scene.channelUV(out.mesh,1,r.point(1f64,0f64,0f64),"pigment")?;
    return Ok(out.mesh.indices==[0,1,2,3,2,4]&&sampled.uvSet==2&&sampled.uv==uv(0.5f64,0f64)&&pigment.uv==uv(0f64,0f64)&&
        out.cornerTints==[1f64,1f64,1f64,1f64,1f64,1f64,1f64,1f64,1f64,1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64]);
}
fn test_alternate_seam_and_scene_sampler()->Bool {return panel().fold(fn(doc)=>streams(doc)==Ok(true),fn(e)=>false);}
fn boundPick(doc:chan.Document)->Result<Bool,String> {
    let mesh=model.sceneChannels(doc,"panel","tile",None,[])?;
    let source=model.Slot{kind:"mesh",asset:"panel",object:"tile",part:None,primitive:0};
    let frame=model.Frame{width:1,height:1,sources:[source],surface:[0],triangle:[1],weights:[r.point(1f64,0f64,0f64)]};
    let hit=model.pickChannel(doc,mesh,frame,0,0,"islands",2)?;
    return Ok(hit.selection.set==2&&hit.uv==Some(uv(0.5f64,0f64))&&hit.selection.ids==["f/1"]&&hit.selection.faces==["f/1"]&&
        u.restore(doc.base,hit.selection).fold(fn(x)=>false,fn(e)=>true));
}
fn test_secondary_model_pick()->Bool {return panel().fold(fn(doc)=>boundPick(doc)==Ok(true),fn(e)=>false);}
fn packed(doc:chan.Document)->Bool {
    let result=chan.prepare(doc,2,doc.revision,pack.Options{..pack.defaults(),maxStretch:3f64});
    return result.fold(fn(q)=>q.revision=="11b-1cbk3go-pou5r8"&&q.base.mesh==doc.base.mesh&&q.tints==doc.tints,fn(e)=>false);
}
fn test_pack_bound_set()->Bool {return panel().fold(fn(doc)=>packed(doc),fn(e)=>false);}
fn tinted(doc:chan.Document)->Result<Bool,String> {
    let red=chan.Tint{color:[1f64,0f64,0f64,0.5f64],tolerance:0f64,all:false};
    let hit=chan.selectTint(doc,2,red)?;
    let miss=chan.selectTint(doc,2,chan.Tint{..red,all:true})?;
    let blank=chan.selectTint(doc,0,chan.Tint{..red,color:[1f64,1f64,1f64],tolerance:1f64})?;
    return Ok(hit.selection.ids==["f/1"]&&hit.matches==[chan.Matched{face:"f/1",corners:["c/1/0"]}]&&
        length(miss.selection.ids)==0&&blank.selection.ids==["f/1"]);
}
fn test_rgba_matched_corners()->Bool {return panel().fold(fn(doc)=>tinted(doc)==Ok(true),fn(e)=>false);}
fn atlas(doc:chan.Document)->Result<Bool,String> {
    let overlay=chan.inspect(doc,2)?;
    let mapped=u.withAtlases(overlay,[u.Atlas{material:"default",width:9,height:5}])?;
    let pick=u.pickAtlas(mapped,u.Pick{..u.at("corners",uv(4f64,0f64)),pixels:true,face:"f/1"})?;
    return Ok(mapped.revision==doc.revision&&mapped.bindings.map(fn(q)=>q.name)==["bake","pigment"]&&
        mapped.corners.map(fn(c)=>c.texel).at_or(3,None)==Some(uv(4f64,0f64))&&pick.ids==["c/1/0"]&&pick.set==2);
}
fn test_bound_atlas_coordinates()->Bool {return panel().fold(fn(doc)=>atlas(doc)==Ok(true),fn(e)=>false);}
