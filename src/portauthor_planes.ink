module StudioAuthorPlanes;
import "std:json" as j;
import "js_math.ink" as math;
import "portauthor_core.ink" as c;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_assets.ink" as assets;
import "portauthor_references.ink" as a;
import "portauthor_tile_sources.ink" as src;
import "portauthor_tile_palette.ink" as m;
import "portauthor_tilesets.ink" as t;
import "portauthor_scene_links.ink" as links;
import "portauthor_placement.ink" as p;
import "portauthor_prefabs.ink" as pref;

fn axis(row:j.Json,key:String,base:List<f64>)->List<f64> {return if d.has(row,key) {f.vector(row,key)} else {base};}
fn raw(scene:j.Json)->j.Json {return m.defaults(scene,"constructionPlane",j.object([]));}
fn read(row:j.Json)->p.Plane {
    let base=p.defaults();
    let grid=m.defaults(row,"grid",j.number("1"));
    let steps=if a.array(grid) {assets.numbers(grid)} else {[d.number(grid)]};
    return p.Plane{origin:axis(row,"origin",base.origin),right:axis(row,"right",base.right),up:axis(row,"up",base.up),
        grid:steps,rounding:d.text(row,"rounding"),lock:d.text(row,"lock")};
}
fn planeJson(plane:p.Plane)->j.Json {
    let grid=if length(plane.grid)==1 {m.number(plane.grid.at_or(0,1f64))} else {src.nums(plane.grid)};
    let result=j.object([d.member("origin",src.nums(plane.origin)),d.member("right",src.nums(plane.right)),d.member("up",src.nums(plane.up)),d.member("grid",grid)]);
    return m.optional(m.optional(result,"rounding",j.text(plane.rounding),plane.rounding!=""),"lock",j.text(plane.lock),plane.lock!="");
}
fn anchorValid(row:j.Json)->Bool {
    let ids=f.strings(d.get(row,"vertices"));
    let at=f.number(row,"at");
    let up=f.vector(row,"referenceUp");
    return a.only(row,["object","edge","vertices","at","degrees","referenceUp"]) &&
        f.label(d.text(row,"object"),256)!="" && f.label(d.text(row,"edge"),256)!="" &&
        length(ids)==2 && length(ids.filter(fn(id)=>f.label(id,256)!=""))==2 && m.unique(ids) &&
        at>=0f64 && at<=1f64 && is_finite(f.number(row,"degrees")) && p.vector(up,3) && c.len(up)>0f64 && is_finite(c.len(up));
}
fn validate(row:j.Json)->String {
    if !a.only(row,["origin","right","up","grid","rounding","lock","edgeAnchor"]) {
        return "A construction plane needs an origin, axes, grid settings, and an optional axis lock or edge anchor";
    }
    let anchor=d.get(row,"edgeAnchor");
    if anchor!=j.null() && !anchorValid(anchor) {return "An edge anchor needs a mesh, edge, directed endpoints, fraction, tilt angle, and reference up";}
    if d.get(row,"lock")!=j.null() {
        if anchor!=j.null() {return "Choose an axis lock or an edge anchor";}
        if !m.has(["x","y","z"],d.text(row,"lock")) {return "Construction plane lock must be x, y, or z";}
    }
    if a.array(d.get(row,"grid")) && length(f.values(row,"grid"))!=2 {return "Construction plane grid needs a positive interval or two positive intervals";}
    if d.has(row,"rounding") && d.text(row,"rounding")=="" {return "Construction plane rounding must be nearest, floor, or ceiling";}
    return "";
}
pub fn resolve(row:j.Json)->d.View {
    let error=validate(row);
    if error!="" {return f.fail(error);}
    let frame=p.resolve(read(row));
    if frame.error!="" {return f.fail(frame.error);}
    let anchor=d.get(row,"edgeAnchor");
    let plane=m.optional(planeJson(frame.plane),"edgeAnchor",anchor,anchor!=j.null());
    return f.ok(j.object([d.member("plane",plane),d.member("axes",j.array(frame.axes.map(fn(v)=>src.nums(v))))]));
}
fn axes(frame:d.View)->List<List<f64>> {return f.values(frame.snapshot,"axes").map(fn(v)=>assets.numbers(v));}
fn placement(frame:d.View)->p.Frame {
    return p.Frame{plane:read(d.get(frame.snapshot,"plane")),axes:axes(frame),error:frame.error};
}
fn preset(kind:String,grid:j.Json,detail:List<j.Member>)->d.View {
    let result=resolve(j.object([d.member("grid",grid)]));
    if result.error!="" {return result;}
    return f.ok(j.object([m.text("kind",kind),d.member("grid",grid)].concat(detail)));
}
pub fn gridPreset(scene:j.Json,req:j.Json,project:Option<f64>)->d.View {
    let kind=d.text(req,"kind");
    let specified=d.has(req,"tileset");
    if !a.only(req,["kind","tileset","moduleSize"]) || !m.has(["module","brick","texel"],kind) ||
        (specified && kind!="brick") || (d.has(req,"moduleSize") && kind!="module") {
        return f.fail("Use a texel, brick, or module construction grid preset");
    }
    if kind=="module" {return preset(kind,m.defaults(req,"moduleSize",j.number("1")),[]);}
    let lib=t.fromScene(scene);
    if lib.error!="" {return f.fail(lib.error);}
    let scale=if lib.texelsPerUnit==j.null() {project.fold(fn(n)=>n,fn(unit)=>16f64)} else {d.number(lib.texelsPerUnit)};
    if !is_finite(scale) || scale<=0f64 {return f.fail("Texels per unit must be a finite positive number");}
    let detail=[d.member("texelsPerUnit",m.number(scale))];
    if kind=="texel" {return preset(kind,m.number(1f64/scale),detail);}
    let id=d.text(req,"tileset");
    let result=t.grid(lib,if specified {Some(id)} else {None});
    if result.error!="" {return result;}
    let size=d.get(result.snapshot,"tileSize");
    if size==j.null() && specified {return f.fail(string_concat("Set tile dimensions for ",string_concat(id," before using its brick grid")));}
    let grid=if size==j.null() {src.pair(16f64/scale,8f64/scale)} else {src.pair(f.number(size,"width")/scale,f.number(size,"height")/scale)};
    return preset(kind,grid,if specified {detail.concat([m.text("tileset",id)])} else {detail});
}
fn basis(index:u32,sign:f64)->List<f64> {return p.zero().map_indexed(fn(i)=>fn(v)=>if i==index {sign} else {0f64});}
fn strongest(back:List<f64>)->u32 {
    var index:u32=2;
    let axes:List<u32>=[0,1];
    for i in axes {if c.better(math.abs(back.at_or(i,0f64)),math.abs(back.at_or(index,0f64))) {index=i;}}
    return index;
}
fn orient(base:p.Plane,camera:pref.Camera,index:u32)->p.Plane {
    let normal=basis(index,c.facing(camera.back.at_or(index,0f64)));
    var best:f64=-10f64;
    var result:p.Plane=base;
    let axes:List<u32>=[0,1,2];
    for i in axes {
        if i!=index {
            for sign in [1f64,-1f64] {
                let right=basis(i,sign);
                let up=p.clean(c.cross(normal,right));
                let score=c.score(c.dot(right,camera.right),c.dot(up,camera.up));
                if c.better(score,best) {best=score;result=p.Plane{..base,right:right,up:up};}
            }
        }
    }
    return result;
}
fn cameraJson(camera:pref.Camera)->j.Json {
    return j.object([d.member("eye",src.nums(camera.eye)),d.member("right",src.nums(camera.right)),
        d.member("up",src.nums(camera.up)),d.member("back",src.nums(camera.back))]);
}
fn picked(frame:p.Frame,camera:pref.Camera,lock:String)->d.View {
    let names=["x","y","z"];
    if lock!="" && !m.has(names,lock) {return f.fail("Construction plane lock must be x, y, or z");}
    let index=if lock=="" {strongest(camera.back)} else {a.slot(names,lock)};
    let normal=frame.axes.at_or(2,[]);
    let kept=lock!="" && (frame.plane.lock==lock || c.aligned(normal.at_or(index,0f64),c.dot(normal,camera.back)));
    let base=p.Plane{..frame.plane,lock:lock};
    let result=resolve(planeJson(if kept {base} else {orient(base,camera,index)}));
    if result.error!="" {return result;}
    return f.ok(d.overlay(result.snapshot,[m.text("axis",names.at_or(index,"")),d.member("kept",j.boolean(kept)),d.member("camera",cameraJson(camera))]));
}
pub fn pick(row:j.Json,camera:pref.Camera,options:j.Json)->d.View {
    let current=resolve(row);
    if current.error!="" {return current;}
    if !p.vector(camera.eye,3) || !p.vector(camera.right,3) || !p.vector(camera.up,3) || !p.vector(camera.back,3) {return f.fail("pose requires a finite eye and camera axes");}
    if !pref.validCamera(camera) {return f.fail("pose axes must be right-handed and orthonormal");}
    if d.get(row,"edgeAnchor")!=j.null() {return f.fail("Detach the edge anchor before picking a camera plane");}
    if d.get(options,"lock")!=j.null() && d.text(options,"lock")=="" {return f.fail("Construction plane lock must be x, y, or z");}
    return picked(placement(current),camera,if d.has(options,"lock") {d.text(options,"lock")} else {d.text(row,"lock")});
}
pub fn commit(editor:d.Editor,result:d.View)->d.Editor {
    if result.error!="" {return d.Editor{..editor,error:result.error};}
    let row=if d.has(result.snapshot,"plane") {d.get(result.snapshot,"plane")} else {m.set(raw(links.snapshot(editor)),"grid",d.get(result.snapshot,"grid"))};
    let checked=resolve(row);
    if checked.error!="" {return d.Editor{..editor,error:checked.error};}
    let patch=j.object([d.member("constructionPlane",d.get(checked.snapshot,"plane"))]);
    return links.commit(editor,links.Plan{patch:patch,report:result.snapshot,error:""},"Set construction plane");
}

// Resolve direct placement origins without baking prefab solids or moving
// the retained selection. Named sockets need their external asset context.
pub fn instanceOrigin(scene:j.Json,request:j.Json)->d.View {
    let id=d.text(request,"instance");
    let kind=d.text(request,"instanceKind");
    if !a.only(request,["kind","instance","instanceKind","anchor"]) || f.label(id,256)=="" ||
        (d.has(request,"instanceKind") && !m.has(["prefab","asset-part"],kind)) {
        return f.fail("Snap the construction origin to a vertex, instance, named object point, selection bounds, or selection average");
    }
    let instances=d.get(scene,"instances");
    let parts=d.get(scene,"assetParts");
    let prefab=kind!="asset-part" && d.has(instances,id);
    let asset=kind!="prefab" && d.has(parts,id);
    if !asset && !prefab {return f.fail(string_concat("Unknown scene instance ",id));}
    if asset && prefab {return f.fail(string_concat("Instance ",string_concat(id," is ambiguous. Choose prefab or asset-part")));}
    if d.has(request,"anchor") {return f.fail("Named anchors need a bound instance socket");}
    if asset {
        let transform=d.get(d.get(parts,id),"transform");
        let position=if d.get(transform,"position")==j.null() {p.zero()} else {f.vector(transform,"position")};
        if !p.vector(position,3) {return f.fail("invalid position");}
        return f.ok(d.overlay(request,[m.text("instanceKind","asset-part"),d.member("target",src.nums(position))]));
    }
    let selection=links.targets(instances,[id]);
    if selection.error!="" {return f.fail(selection.error);}
    return f.ok(d.overlay(request,d.fields(selection.rows.at_or(0,j.null()))));
}
