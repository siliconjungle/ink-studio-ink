module StudioAuthorTileFaces;
import "portauthor_planes.ink" as planes;
import "portauthor_plane_edges.ink" as edges;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as a;
import "portauthor_families.ink" as f;
import "portauthor_properties.ink" as props;
import "portauthor_assets.ink" as assets;
import "portauthor_placement.ink" as place;
import "portauthor_tile_palette.ink" as m;
import "portauthor_tilesets.ink" as t;
import "portauthor_tile_sources.ink" as src;
import "portauthor_edits.ink" as edits;
import "portauthor_scene_links.ink" as links;
import "portauthor_mesh_session.ink" as session;
import "portauthor_topology.ink" as topology;
import "portauthor_tile_session.ink" as tiles;

fn keys()->List<String> {return ["object","part","face","selection","origin","right","up","planeAt","snapGrid","texelsPerUnit","brushScale","material","paint","uvInset","worldSize","materialDefinition"];}
fn check(req:j.Json)->String {
    if !a.only(req,keys()) || !src.name(d.text(req,"object")) || !src.name(d.text(req,"face")) ||
        (d.has(req,"part") && !src.name(d.text(req,"part"))) || (d.has(req,"material") && !src.name(d.text(req,"material"))) ||
        !t.validPick(d.get(req,"selection")) {return "Tile placement needs object and face IDs and a version 1 exact tileset selection";}
    if d.has(req,"planeAt") && (d.has(req,"origin") || d.has(req,"right") || d.has(req,"up")) {
        return "Choose plane grid coordinates or an explicit tile frame";
    }
    let snap=m.defaults(req,"snapGrid",j.boolean(false));
    if snap!=j.boolean(false) && (snap!=j.boolean(true) || !d.has(req,"planeAt")) {return "Grid snapping needs a construction plane placement";}
    return "";
}
fn frame(scene:j.Json,req:j.Json)->place.Frame {
    if d.has(req,"planeAt") {return planes.placement(edges.forScene(scene));}
    let raw=j.object(d.fields(req).filter(fn(q)=>m.has(["origin","right","up"],q.key)));
    return place.resolve(planes.read(raw));
}
fn retainedPlane(scene:j.Json,frame:place.Frame)->j.Json {
    let anchor=d.get(planes.raw(scene),"edgeAnchor");
    return m.optional(planes.planeJson(frame.plane),"edgeAnchor",anchor,anchor!=j.null());
}
fn scale(req:j.Json,defaultDensity:j.Json,project:Option<f64>,cell:Option<List<f64>>)->d.View {
    let supplied=d.get(req,"texelsPerUnit");
    let prior=if defaultDensity==j.null() {project.fold(fn(v)=>v,fn(unit)=>16f64)} else {d.number(defaultDensity)};
    let density=if supplied==j.null() {prior} else {d.number(supplied)};
    let zoom=d.number(m.defaults(req,"brushScale",j.number("1")));
    if !is_finite(density) || density<=0f64 {return f.fail("Texels per unit must be a finite positive number");}
    if !is_finite(zoom) || zoom<=0f64 {return f.fail("Brush scale must be a finite positive number");}
    let pick=d.get(req,"selection");
    let world=f.vector(req,"worldSize");
    if d.has(req,"worldSize") && (!place.vector(world,2) || length(world.filter(fn(v)=>v<=0f64))>0) {return f.fail("World size needs a positive finite width and height");}
    let ordinary=[f.number(pick,"width")*zoom/density,f.number(pick,"height")*zoom/density];
    let size=cell.fold(fn(v)=>v,fn(unit)=>if length(world)>0 {world} else {ordinary});
    if !place.vector(size,2) || length(size.filter(fn(v)=>v<=0f64))>0 {return f.fail("World tile extent must be a finite positive number");}
    return f.ok(j.object([d.member("density",m.number(density)),d.member("brushScale",m.number(zoom)),d.member("size",src.nums(size))]));
}
fn active(doc:j.Json)->List<j.Json> {
    var result:List<j.Json>=[];
    for pair in d.fields(d.get(doc,"uvBindings")) {
        let prior=result;
        if d.number(pair.value)>0f64 && length(prior.filter(fn(v)=>v==pair.value))==0 {result=result.concat([pair.value]);}
    }
    return result;
}
fn enrich(scene:j.Json,req:j.Json,crop:src.Crop,base:j.Json)->d.View {
    let key=d.text(d.get(req,"selection"),"tileset");
    let material=links.name(req,"material",string_concat("tileset/",key));
    let definition=d.get(req,"materialDefinition");
    if d.has(req,"materialDefinition") && (d.text(definition,"id")!=material || d.text(d.get(definition,"texture"),"tileset")!=key) {
        return f.fail("A copied material definition must match the material ID and source tileset");
    }
    let row=d.get(d.get(scene,"topologyMeshes"),d.text(req,"object"));
    let slot=f.find(f.values(row,"materials"),material);
    let doc=d.get(row,"document");
    let conflict=row!=j.null() && d.has(req,"part") && d.get(req,"part")!=d.get(row,"part");
    let issues=if conflict {[j.object([m.text("reason","different-mesh-part")])]} else {[]};
    let all=issues.concat(src.conflicts(row,slot,material,key,definition));
    let unit=[src.pair(0f64,1f64),src.pair(1f64,1f64),src.pair(1f64,0f64),src.pair(0f64,0f64)];
    let brush=d.overlay(base,[d.member("object",d.get(req,"object")),d.member("part",m.defaults(row,"part",d.get(req,"part"))),
        d.member("existing",row),d.member("doc",doc),d.member("source",crop.source),m.text("material",material),d.member("slot",slot),
        d.member("materialDefinition",definition),d.member("uvSet",m.defaults(d.get(doc,"uvBindings"),"pigment",j.number("0"))),
        d.member("activeSets",j.array(active(doc))),d.member("unitUV",j.array(unit)),d.member("pigmentUV",j.array(crop.pigmentUV)),d.member("conflicts",j.array(all))]);
    return f.ok(brush);
}
record Brush {value:j.Json,frame:place.Frame,error:String,}
fn bad(msg:String)->Brush {return Brush{value:j.null(),frame:place.bad(place.defaults(),msg),error:msg};}
pub fn prepare(scene:j.Json,req:j.Json,project:Option<f64>,cell:Option<List<f64>>)->Brush {
    let problem=check(req);
    if problem!="" {return bad(problem);}
    let library=t.fromScene(scene);
    let selection=d.get(req,"selection");
    let key=d.display(selection,"tileset");
    let asset=t.source(library,key);
    if asset.error!="" {return bad(asset.error);}
    let pick=t.pick(key,asset.snapshot,selection);
    if pick.error!="" {return bad(pick.error);}
    let extent=scale(req,library.texelsPerUnit,project,cell);
    if extent.error!="" {return bad(extent.error);}
    let axes=frame(scene,req);
    if axes.error!="" {return bad(axes.error);}
    let crop=src.paintSource(asset.snapshot,pick.snapshot,selection,req);
    if crop.error!="" {return bad(crop.error);}
    let result=enrich(scene,req,crop,m.set(extent.snapshot,"snapGrid",m.defaults(req,"snapGrid",j.boolean(false))));
    return Brush{value:result.snapshot,frame:axes,error:result.error};
}
fn corner(brush:j.Json,face:String,vertex:String,i:u32,slot:u32)->j.Json {
    let pigment=f.values(brush,"pigmentUV").at_or(slot,j.null());
    let unit=f.values(brush,"unitUV").at_or(slot,j.null());
    let channel=f.number(brush,"uvSet");
    let fields=f.vector(brush,"activeSets").map(fn(v)=>d.member(edits.uvKey(d.token(v)),if channel==v {pigment} else {unit}));
    let id=edits.cornerId(face,d.token(f64_from_u32(i)));
    let row=j.object([m.text("id",id),m.text("vertex",vertex),d.member("uv",if channel==0f64 {pigment} else {unit})]);
    return m.optional(row,"attributes",j.object(fields),length(fields)>0);
}
pub fn cornersFor(brush:Brush,face:String,ids:List<String>,slots:Option<List<u32>>)->List<j.Json> {
    let indices=slots.fold(fn(v)=>v,fn(unit)=>[0,1,2,3]);
    return ids.map_indexed(fn(i)=>fn(id)=>corner(brush.value,face,id,i,indices.at_or(i,0)));
}
fn collisions(brush:j.Json,face:String,binding:String,vertices:List<j.Json>,corners:List<j.Json>)->List<j.Json> {
    let doc=d.get(brush,"doc");
    let faces=f.values(doc,"faces");
    let prior=f.ids(f.values(doc,"vertices"));
    var keys:List<String>=[];
    for row in faces {keys=keys.concat(f.ids(f.values(row,"corners")));}
    let names=keys;
    var errors:List<j.Json>=[];
    if m.has(f.ids(faces),face) {errors=errors.concat([src.conflict("face-id-in-use","face",face)]);}
    if m.has(f.ids(f.values(d.get(brush,"existing"),"bindings")),binding) {errors=errors.concat([src.conflict("binding-id-in-use","binding",binding)]);}
    let v=f.ids(vertices).filter(fn(id)=>m.has(prior,id)).map(fn(id)=>src.conflict("vertex-id-in-use","vertex",id));
    let c=f.ids(corners).filter(fn(id)=>m.has(names,id)).map(fn(id)=>src.conflict("corner-id-in-use","corner",id));
    return errors.concat(v).concat(c);
}
pub fn polygonStamp(brush:Brush,face:String,ids:List<String>,vertices:List<j.Json>,slots:Option<List<u32>>)->j.Json {
    let source=d.get(brush.value,"source");
    let data=slots.fold(fn(v)=>m.set(source,"uvCorners",j.array(v.map(fn(i)=>m.integer(i)))),fn(unit)=>source);
    let key=edits.sourceId(face);
    let binding=src.binding(key,face,data);
    let corners=cornersFor(brush,face,ids,slots);
    let polygon=j.object([m.text("id",face),d.member("material",d.get(brush.value,"material")),d.member("corners",j.array(corners))]);
    return j.object([d.member("polygon",polygon),d.member("binding",binding),d.member("vertices",j.array(vertices)),
        d.member("conflicts",j.array(collisions(brush.value,face,key,vertices,corners)))]);
}
fn vertex(face:String,i:u32,pos:List<f64>,shared:List<j.Json>)->j.Json {
    if i<length(shared) {return shared.at_or(i,j.null());}
    let row=j.object([m.text("id",edits.vertexId(face,d.token(f64_from_u32(i)))),d.member("position",src.nums(pos))]);
    let weights=d.get(shared.at_or(3-i,j.null()),"weights");
    return m.optional(row,"weights",weights,weights!=j.null());
}
pub fn stamp(brush:Brush,face:String,anchor:List<f64>,shared:Option<List<j.Json>>)->j.Json {
    let existing=shared.fold(fn(v)=>v,fn(unit)=>[]);
    let size=f.vector(brush.value,"size");
    let right=brush.frame.axes.at_or(0,[]);
    let up=brush.frame.axes.at_or(1,[]);
    let end=if length(existing)>1 {f.vector(existing.at_or(1,j.null()),"position")} else {edits.stampPoint(anchor,right,size.at_or(0,0f64))};
    let h=size.at_or(1,0f64);
    let positions=[anchor,end,edits.stampPoint(end,up,h),edits.stampPoint(anchor,up,h)];
    let ring=positions.map_indexed(fn(i)=>fn(v)=>vertex(face,i,v,existing));
    return polygonStamp(brush,face,f.ids(ring),shared.fold(fn(v)=>ring.drop(2),fn(unit)=>ring),None);
}

// Use the existing topology builder for edge identity, polygon checks and
// connectivity. Preserve authored streams and binding metadata verbatim.
fn geometry(id:String,doc:j.Json,vertices:List<j.Json>,faces:List<j.Json>)->Result<topology.Mesh,String> {
    let vs=vertices.map(fn(v)=>session.readVertex(v));
    let fs=faces.map(fn(q)=>session.readFace(q));
    if doc==j.null() {return topology.create(id,vs,fs);}
    let prior=session.restore(doc)?;
    return topology.edit(prior,topology.Patch{..topology.patch(),vertices:vs,faces:fs});
}
fn material(brush:Brush)->j.Json {
    let raw=d.get(brush.value,"materialDefinition");
    return if raw!=j.null() {raw} else {src.materialRow(d.text(brush.value,"material"),d.get(brush.value,"source"))};
}
fn assembled(brush:Brush,brushes:List<Brush>,stamps:List<j.Json>,doc:j.Json)->j.Json {
    let before=d.get(brush.value,"existing");
    let part=d.get(brush.value,"part");
    let base=if before==j.null() {m.optional(j.object([]),"part",part,part!=j.null())} else {before};
    let bindings=f.values(base,"bindings").concat(stamps.map(fn(row)=>d.get(row,"binding")));
    let added=brushes.filter(fn(item)=>d.get(item.value,"slot")==j.null()).map(fn(item)=>material(item));
    let materials=f.values(base,"materials").concat(added);
    return d.overlay(base,[d.member("document",doc),d.member("bindings",j.array(bindings)),d.member("materials",j.array(materials))]);
}
pub fn append(brush:Brush,stamps:List<j.Json>,brushes:Option<List<Brush>>)->d.View {
    let before=d.get(brush.value,"doc");
    let existing=d.get(brush.value,"existing");
    if d.has(existing,"shapeKeys") || d.has(existing,"attachments") || length(f.values(existing,"modifiers"))>0 {
        return f.fail("Tile append requires a static mesh without attachments, modifiers or shape keys");
    }
    var added:List<j.Json>=[];
    for row in stamps {added=added.concat(f.values(row,"vertices"));}
    let vertices=added;
    let faces=stamps.map(fn(row)=>d.get(row,"polygon"));
    let built=geometry(d.text(brush.value,"object"),before,vertices,faces);
    let issue=built.fold(fn(v)=>"",fn(e)=>e);
    if issue!="" {return f.fail(issue);}
    let raw=built.fold(fn(v)=>session.snapshot(v),fn(e)=>j.null());
    let doc=d.overlay(raw,[d.member("vertices",j.array(f.values(before,"vertices").concat(vertices))),d.member("faces",j.array(f.values(before,"faces").concat(faces)))]);
    return f.ok(assembled(brush,brushes.fold(fn(v)=>v,fn(unit)=>[brush]),stamps,doc));
}
fn report(brush:Brush,face:String,stampRow:j.Json,conflicts:List<j.Json>)->j.Json {
    let b=brush.value;
    let part=d.get(b,"part");
    let def=d.get(b,"materialDefinition");
    let header=d.overlay(src.version("ink-studio/tileset-face-placement"),[d.member("object",d.get(b,"object"))]);
    let prefix=m.optional(header,"part",part,part!=j.null());
    let details=d.overlay(prefix,[m.text("face",face),d.member("source",d.get(b,"source")),d.member("material",d.get(b,"material"))]);
    return d.overlay(m.optional(details,"materialDefinition",def,def!=j.null()),[m.text("binding",edits.sourceId(face)),d.member("texelsPerUnit",d.get(b,"density")),
        d.member("brushScale",d.get(b,"brushScale")),d.member("size",d.get(b,"size")),d.member("vertices",d.get(stampRow,"vertices")),
        d.member("corners",d.get(d.get(stampRow,"polygon"),"corners")),d.member("uvSet",d.get(b,"uvSet")),
        d.member("conflicts",j.array(conflicts)),d.member("canCommit",j.boolean(length(conflicts)==0))]);
}
pub fn plan(scene:j.Json,req:j.Json,project:Option<f64>)->d.View {
    let brush=prepare(scene,req,project,None);
    if brush.error!="" {return f.fail(brush.error);}
    let face=d.text(req,"face");
    let plane=d.has(req,"planeAt");
    let at=f.vector(req,"planeAt");
    let snap=d.get(brush.value,"snapGrid")==j.boolean(true);
    let grid=if snap {place.quantize(brush.frame,at,0f64)} else {at};
    let anchor=if plane {place.point(brush.frame,grid)} else {brush.frame.plane.origin};
    if !place.vector(anchor,3) {return f.fail("Use two finite grid coordinates");}
    let placement=stamp(brush,face,anchor,None);
    let conflicts=f.values(brush.value,"conflicts").concat(f.values(placement,"conflicts"));
    let info=report(brush,face,placement,conflicts);
    let evidence=if plane {d.overlay(info,[d.member("constructionPlane",retainedPlane(scene,brush.frame)),d.member("planeAt",src.nums(at))])} else {info};
    let result=j.object([d.member("report",m.optional(evidence,"gridAt",src.nums(grid),snap))]);
    if length(conflicts)>0 {return f.ok(result);}
    let row=append(brush,[placement],None);
    if row.error!="" {return row;}
    return f.ok(m.set(result,"row",row.snapshot));
}
pub fn commit(editor:d.Editor,result:d.View)->d.Editor {
    if result.error!="" {return d.Editor{..editor,error:result.error};}
    let reportRow=d.get(result.snapshot,"report");
    if d.get(reportRow,"canCommit")!=j.boolean(true) {return d.Editor{..editor,error:"Resolve tile placement conflicts before committing"};}
    if !d.has(result.snapshot,"row") {return editor;}
    let meshes=props.mapAt(links.snapshot(editor),"topologyMeshes");
    let next=m.set(meshes,d.text(reportRow,"object"),d.get(result.snapshot,"row"));
    return t.commit(editor,f.ok(j.object([d.member("topologyMeshes",next)])),"Edit tile face");
}
pub fn placeSelected(editor:d.Editor,req:j.Json,project:Option<f64>)->d.Editor {
    let input=m.set(req,"selection",tiles.selection(editor));
    return commit(editor,plan(links.snapshot(editor),input,project));
}
