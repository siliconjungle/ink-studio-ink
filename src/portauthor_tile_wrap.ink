module StudioAuthorTileWrap;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_references.ink" as a;
import "portauthor_tile_palette.ink" as m;
import "portauthor_tilesets.ink" as t;
import "portauthor_tile_sources.ink" as src;
import "portauthor_edits.ink" as edits;
import "portauthor_scene_links.ink" as links;
import "portauthor_mesh_session.ink" as session;
import "portauthor_mesh_revision.ink" as revision;

fn normalize(value:j.Json)->d.View {
    if !a.only(value,["u","v","repeats","offset"]) {return f.fail("Use tileset wrap settings with u, v, repeats and offset");}
    let modes=["clamp","repeat","mirror"];
    let row=d.overlay(j.object([m.text("u","clamp"),m.text("v","clamp"),d.member("repeats",src.pair(1f64,1f64)),d.member("offset",src.pair(0f64,0f64))]),d.fields(value));
    let count=f.vector(row,"repeats");
    let offset=f.vector(row,"offset");
    if !m.has(modes,d.text(row,"u")) || !m.has(modes,d.text(row,"v")) || length(count)!=2 || length(offset)!=2 || !edits.validWrap(count,offset) {
        return f.fail("Wrap modes are clamp, repeat or mirror. Repeats must be positive and phase values bounded.");
    }
    return f.ok(row);
}
fn eligible(binding:j.Json)->Bool {
    return src.isSourceBinding(binding) && !src.truth(binding,"review") && !src.truth(d.get(binding,"data"),"review") && d.has(d.get(binding,"data"),"wrap");
}
fn atlas(data:j.Json,asset:j.Json)->Bool {
    let dims=f.vector(data,"atlasSize");
    return dims.at_or(0,0f64)==f.number(asset,"width") && dims.at_or(1,0f64)==f.number(asset,"height");
}
fn active(binding:j.Json,faces:List<j.Json>,materials:List<j.Json>,library:t.Library)->d.View {
    let data=d.get(binding,"data");
    let rule=normalize(d.get(data,"wrap"));
    if rule.error!="" {return rule;}
    let polygon=f.find(faces,d.text(binding,"element"));
    let material=f.find(materials,d.text(polygon,"material"));
    let key=d.text(d.get(material,"texture"),"tileset");
    let selection=d.get(data,"selection");
    if key=="" || key!=d.text(selection,"tileset") {return f.ok(j.null());}
    let asset=t.source(library,key);
    if asset.error!="" {return asset;}
    if !atlas(data,asset.snapshot) {return f.ok(j.null());}
    let rect=t.pick(key,asset.snapshot,selection);
    if rect.error!="" {return rect;}
    return f.ok(j.object([d.member("rect",rect.snapshot),d.member("rule",rule.snapshot)]));
}
pub fn activeWraps(bindings:List<j.Json>,faces:List<j.Json>,materials:List<j.Json>,library:t.Library)->d.View {
    let wrapped=bindings.filter(fn(q)=>eligible(q));
    if length(wrapped)==0 {return f.ok(j.null());}
    var result:j.Json=j.object([]);
    var error:String="";
    for binding in wrapped {
        if error=="" {
            let value=active(binding,faces,materials,library);
            error=value.error;
            if value.snapshot!=j.null() {
                let id=d.text(binding,"element");
                if d.has(result,id) {error="A face needs one retained tileset wrap binding";}
                result=m.set(result,id,value.snapshot);
            }
        }
    }
    return if error=="" {f.ok(result)} else {f.fail(error)};
}
fn blocked(info:j.Json,reason:String)->d.View {
    let issues=j.array([j.object([m.text("reason",reason)])]);
    let report=d.overlay(info,[d.member("canCommit",j.boolean(false)),d.member("conflicts",issues)]);
    return f.ok(j.object([d.member("report",report)]));
}
fn texture(row:j.Json,material:String)->String {
    let baked=f.values(row,"bakes").filter(fn(b)=>d.text(b,"material")==material && !src.truth(b,"invalidated") && d.has(d.get(b,"maps"),"texture"));
    let texture=d.get(d.get(baked.at_or(0,j.null()),"maps"),"texture");
    let slot=f.find(f.values(row,"materials"),material);
    return d.text(if texture==j.null() {d.get(slot,"texture")} else {texture},"tileset");
}
fn statistics(doc:j.Json,face:j.Json)->d.View {
    let mesh=session.restore(doc);
    let error=mesh.fold(fn(v)=>"",fn(e)=>e);
    if error!="" {return f.fail(error);}
    let polygons=f.values(doc,"faces");
    var triangles:u32=0;
    for row in polygons {triangles=triangles+length(f.values(row,"corners"))-2;}
    let rev=mesh.fold(fn(v)=>revision.revision(v),fn(e)=>"");
    return f.ok(j.object([d.member("faceTriangles",m.integer(length(f.values(face,"corners"))-2)),d.member("meshFaces",m.integer(length(polygons))),
        d.member("meshTriangles",m.integer(triangles)),m.text("geometryRevision",rev),d.member("canCommit",j.boolean(true)),d.member("conflicts",j.array([]))]));
}
fn update(info:j.Json,row:j.Json,polygon:j.Json,binding:j.Json,rule:j.Json)->d.View {
    let counts=statistics(d.get(row,"document"),polygon);
    if counts.error!="" {return counts;}
    let data=d.get(binding,"data");
    let previous=d.get(data,"wrap");
    let base=d.overlay(info,[d.member("binding",d.get(binding,"id")),d.member("selection",d.get(data,"selection")),d.member("before",previous),d.member("after",rule)]);
    let result=j.object([d.member("report",d.overlay(base,d.fields(counts.snapshot)))]);
    if src.sameMaterial(previous,rule) {return f.ok(result);}
    let next=m.optional(links.without(data,"wrap"),"wrap",rule,rule!=j.null());
    let bindings=f.values(row,"bindings").map(fn(v)=>if v==binding {m.set(v,"data",next)} else {v});
    return f.ok(m.set(result,"row",m.set(row,"bindings",j.array(bindings))));
}
fn check(scene:j.Json,info:j.Json,row:j.Json,polygon:j.Json,binding:j.Json,rule:j.Json)->d.View {
    let data=d.get(binding,"data");
    let selection=d.get(data,"selection");
    let id=texture(row,d.text(polygon,"material"));
    if id=="" || id!=d.text(selection,"tileset") {return blocked(info,"source-material-changed");}
    let asset=t.source(t.fromScene(scene),id);
    if asset.error!="" {return asset;}
    if !atlas(data,asset.snapshot) {return blocked(info,"source-atlas-size-changed");}
    let pick=t.pick(id,asset.snapshot,selection);
    if pick.error!="" {return pick;}
    return update(info,row,polygon,binding,rule);
}
pub fn planWrap(scene:j.Json,req:j.Json)->d.View {
    let id=d.text(req,"object");
    let face=d.text(req,"face");
    if !a.only(req,["object","part","face","wrap"]) || !src.name(id) || !src.name(face) ||
        (d.has(req,"part") && !src.name(d.text(req,"part"))) || !d.has(req,"wrap") {
        return f.fail("Choose a placed tile face and supply wrap settings or null to clear them");
    }
    let value=d.get(req,"wrap");
    let rule=if value==j.null() {f.ok(value)} else {normalize(value)};
    if rule.error!="" {return rule;}
    let info=d.overlay(src.version("ink-studio/tileset-face-wrap"),[m.text("mode","wrap"),m.text("id",face),m.text("object",id),m.text("face",face)]);
    let row=d.get(d.get(scene,"topologyMeshes"),id);
    let polygon=f.find(f.values(d.get(row,"document"),"faces"),face);
    if polygon==j.null() || (d.has(req,"part") && d.get(row,"part")!=d.get(req,"part")) {return blocked(info,"face-not-authored");}
    let candidates=f.values(row,"bindings").filter(fn(q)=>src.isSourceBinding(q) && d.text(q,"element")==face &&
        !src.truth(q,"review") && (value==j.null() || !src.truth(d.get(q,"data"),"review")));
    if length(candidates)!=1 {return blocked(info,"missing-or-ambiguous-tile-source");}
    let binding=candidates.at_or(0,j.null());
    if value==j.null() {return update(info,row,polygon,binding,value);}
    return check(scene,info,row,polygon,binding,rule.snapshot);
}
