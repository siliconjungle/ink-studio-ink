module AuthorPlaneScene;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_tile_palette.ink" as m;
import "../src/portauthor_tile_sources.ink" as src;
import "../src/portauthor_planes.ink" as planes;
import "../src/portauthor_plane_edges.ink" as edges;
import "../src/portauthor_tile_faces.ink" as faces;
import "../src/portauthor_scene_layers.ink" as layers;
import "../src/portauthor_scene_links.ink" as links;

// Use the pinned Node setup in author_planes.test.ink for the wall and camera traces.
fn obj(key:String,v:j.Json)->j.Json {return j.object([d.member(key,v)]);}
fn n(key:String,v:u32)->j.Member {return d.member(key,m.integer(v));}
fn scene()->j.Json {
    let size=j.object([n("width",2),n("height",1),n("paddingX",1),n("offsetX",1)]);
    let source=j.object([n("version",1),n("width",4),n("height",2),m.text("encoding","indexed8"),m.text("data","AAECAQIAAQI="),
        d.member("palette",src.nums([1122867f64,16711680f64,11259375f64])),d.member("tileSize",size)]);
    return j.object([m.text("id","hall"),d.member("solids",j.array([])),d.member("tilesetDefaults",obj("texelsPerUnit",m.integer(8))),d.member("tilesets",obj("town",source))]);
}
fn request()->j.Json {
    let pick=j.object([m.text("format","ink-studio/tileset-selection"),n("version",1),m.text("tileset","town"),n("x",1),n("y",0),n("width",2),n("height",2)]);
    return j.object([m.text("object","wall"),m.text("face","a"),d.member("selection",pick),d.member("origin",src.nums([1f64,2f64,3f64])),
        n("brushScale",2),d.member("paint",obj("rotation",m.integer(90)))]);
}
fn wall()->j.Json {
    let row=d.get(faces.plan(scene(),request(),None).snapshot,"row");
    return m.set(scene(),"topologyMeshes",obj("wall",row));
}
fn options()->j.Json {return j.object([m.text("object","wall"),m.text("edge","edge/[\"a/v0\",\"a/v1\"]"),n("degrees",90),d.member("at",j.number("0.25"))]);}
// F.plan(tilted,{object:'pier',face:'b',selection:pick(1),planeAt:[1,2]}).row.document.vertices[0]
fn test_install()->Bool {
    let sceneDoc=wall();
    let opened=layers.install(d.empty(5),sceneDoc,j.object([]));
    let tilted=planes.commit(opened,edges.tilt(sceneDoc,options()));
    let saved=d.restoreSession(d.empty(5),d.exportSession(tilted));
    let sceneAfter=links.snapshot(saved);
    let placement=j.object([m.text("object","pier"),m.text("face","b"),d.member("selection",d.get(request(),"selection")),d.member("planeAt",src.pair(1f64,2f64))]);
    let plan=faces.plan(sceneAfter,placement,None);
    let mesh=d.get(d.get(plan.snapshot,"row"),"document");
    let position=edges.pos(mesh,"b/v0");
    return saved.current==tilted.current && d.undo(saved).current==opened.current && d.redo(d.undo(saved)).current==saved.current &&
        d.get(d.get(plan.snapshot,"report"),"constructionPlane")==d.get(sceneAfter,"constructionPlane") &&
        position.at_or(0,0f64)==2.125f64 && position.at_or(2,0f64)==5f64;
}
