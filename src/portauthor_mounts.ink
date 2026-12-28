module StudioAuthorMounts;
import "portauthor_imports.ink" as a;
import "portauthor_document.ink" as d;
import "portauthor_revisions.ink" as rev;
import "scene_meshes.ink" as s;
import "std:json" as j;

// Keep authored geometry separate from the previous installation. Reusing
// an imported mesh ID is legal, overwriting an authored mesh is not.
record World {authored:List<s.SceneMesh>,objects:List<String>,installed:List<s.SceneMesh>,assetParts:j.Json,}
record Loaded {id:String,part:j.Json,meshes:List<s.SceneMesh>,}
pub fn world(authored:List<s.SceneMesh>,objects:List<String>)->World {
    return World{authored:authored,objects:objects,installed:[],assetParts:j.object([])};
}
pub fn meshes(w:World)->List<s.SceneMesh> {return w.authored.concat(w.installed);}
fn contains(ids:List<String>,key:String)->Bool {return length(ids.filter(fn(id)=>key==id))>0;}
pub fn install(w:World,imports:List<Loaded>)->Result<World,String> {
    var keys:List<String>=[];
    var error:String="";
    for entry in imports {
        if !a.name(entry.id) || contains(keys,entry.id) {error="Loaded asset parts needs a map of stable IDs";}
        keys=keys.concat([entry.id]);
    }
    if error!="" {return Err(error);}
    return checked(w,imports);
}
fn checked(w:World,imports:List<Loaded>)->Result<World,String> {
    var error:String="";
    let occupied=w.objects.concat(w.authored.map(fn(m)=>m.objectId));
    var ids:List<String>=w.authored.map(fn(m)=>m.id);
    var installed:Buffer<s.SceneMesh>=Buffer.empty();
    for entry in imports {
        let key=entry.id;
        if error=="" && (!d.object(entry.part) || length(entry.meshes)==0) {error=string_concat("Invalid loaded asset part ",key);}
        if error=="" {error=a.missing(key,d.get(entry.part,"bindings"));}
        let part:Option<String>=Some(d.text(entry.part,"part"));
        for m in entry.meshes {
            if error=="" {
                if rev.collides(contains(ids,m.id),contains(occupied,key),m.objectId==key,m.partId==part) {
                    error=string_concat("Asset part ",string_concat(key,string_concat(" collides with scene mesh ",m.id)));
                } else {
                    installed=installed.push(m);
                    ids=ids.concat([m.id]);
                }
            }
        }
    }
    if error!="" {return Err(error);}
    return finish(w,imports,installed.freeze());
}
fn finish(w:World,imports:List<Loaded>,rows:List<s.SceneMesh>)->Result<World,String> {
    if length(rows)+length(w.authored)>32 {return Err("A scene supports up to 32 indexed meshes");}
    if !s.listMeshes(w.authored,true,rows).fold(fn(values)=>true,fn(e)=>false) {
        return Err("Scene meshes need distinct IDs and must fit the scene triangle and texture budgets");
    }
    return Ok(World{..w,installed:rows,assetParts:j.object(imports.map(fn(e)=>d.member(e.id,e.part)))});
}
