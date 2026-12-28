module Studio.PortAuthorTileSession;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_mutations.ink" as edit;
import "portauthor_scene_links.ink" as links;
import "portauthor_scene_layers.ink" as layers;
import "portauthor_tilesets.ink" as t;
import "portauthor_tile_collections.ink" as c;

// Keep editor choices outside the renderable scene, in the same undo transaction.
pub fn install(s:d.Editor,scene:j.Json,external:j.Json)->d.Editor {
    let library=t.fromScene(scene);
    if library.error!="" {return d.Editor{..s,error:library.error};}
    let draft=if s.label=="" {d.begin(s,"Open tile scene")} else {s};
    let loaded=layers.install(draft,scene,external);
    if loaded.error!="" {return d.Editor{..s,error:loaded.error};}
    let fresh=edit.write(loaded,"",[d.member("tileCollection",j.null()),d.member("tileSelection",j.null())],[]);
    return if s.label=="" {d.commit(fresh)} else {fresh};
}
pub fn collection(s:d.Editor)->j.Json {return d.get(s.current,"tileCollection");}
pub fn selection(s:d.Editor)->j.Json {return d.get(s.current,"tileSelection");}
pub fn saveCollection(s:d.Editor,req:j.Json)->d.Editor {
    let result=c.create(links.snapshot(s),req);
    if result.error!="" {return d.Editor{..s,error:result.error};}
    return edit.write(s,"Edit tile collection",[d.member("tileCollection",result.snapshot),d.member("tileSelection",j.null())],[]);
}
fn storePick(s:d.Editor,result:d.View)->d.Editor {
    if result.error!="" {return d.Editor{..s,error:result.error};}
    return edit.write(s,"Select tile",[d.member("tileSelection",d.get(result.snapshot,"selection"))],[]);
}
pub fn selectWeighted(s:d.Editor,seed:f64,key:String)->d.Editor {
    return storePick(s,c.sample(links.snapshot(s),collection(s),seed,key));
}
pub fn selectStep(s:d.Editor,step:f64,seed:Option<f64>)->d.Editor {
    return storePick(s,c.play(links.snapshot(s),collection(s),Some(step),seed));
}
pub fn selectRect(s:d.Editor,id:String,rect:j.Json)->d.Editor {
    let asset=t.source(t.fromScene(links.snapshot(s)),id);
    if asset.error!="" {return d.Editor{..s,error:asset.error};}
    let result=t.pick(id,asset.snapshot,rect);
    if result.error!="" {return d.Editor{..s,error:result.error};}
    return edit.write(s,"Select rectangle",[d.member("tileSelection",result.snapshot)],[]);
}
