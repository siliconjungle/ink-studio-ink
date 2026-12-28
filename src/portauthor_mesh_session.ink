module StudioAuthorMeshSession;
import "portauthor_mesh_revision.ink" as rev;
import "portauthor_edge_settings.ink" as attr;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_properties.ink" as props;
import "portauthor_topology.ink" as t;
import "portauthor_references.ink" as refs;
import "portmesh_core.ink" as k;
import "rig.ink" as r;

// Geometry goes into the scene's topologyMeshes map. Keep the editor
// selection outside the scene row so the scene schema remains unchanged.
record State {mesh:t.Mesh,pick:t.Pick,}
fn text(key:String,value:String)->j.Member {return d.member(key,j.text(value));}
fn num(n:f64)->j.Json {return j.number(if n==0f64 {"0"} else {d.token(n)});}
fn vertex(v:t.Vertex)->j.Json {
    let p=v.position;
    return j.object([text("id",v.id),d.member("position",j.array([num(p.x),num(p.y),num(p.z)]))]);
}
fn edge(e:t.Edge)->j.Json {
    let fields=[text("id",e.id)].concat(attr.fields(t.edgeSettings(e)));
    return j.object(fields.concat([d.member("vertices",j.array([j.text(e.a),j.text(e.b)]))]));
}
fn corner(c:t.Corner)->j.Json {
    let fields=[text("id",c.id),text("vertex",c.vertex),d.member("uv",j.array([num(c.uv.x),num(c.uv.y)]))];
    return if c.pinned {j.object(fields.concat([d.member("uvPinned",j.boolean(true))]))} else {j.object(fields)};
}
fn face(f:t.Face)->j.Json {
    return j.object([text("id",f.id),text("material",f.material),d.member("corners",j.array(f.corners.map(fn(c)=>corner(c))))]);
}
pub fn snapshot(m:t.Mesh)->j.Json {
    return j.object([text("format","ink-studio/mesh-topology"),d.member("version",num(1f64)),text("id",m.id),
        d.member("vertices",j.array(m.vertices.map(fn(v)=>vertex(v)))),d.member("edges",j.array(m.edges.map(fn(e)=>edge(e)))),
        d.member("faces",j.array(m.faces.map(fn(f)=>face(f))))]);
}
fn readVertex(row:j.Json)->t.Vertex {
    let data=refs.items(d.get(row,"position")).map(fn(v)=>d.number(v));
    return t.Vertex{id:d.text(row,"id"),position:r.point(data.at_or(0,0f64),data.at_or(1,0f64),data.at_or(2,0f64))};
}
fn readCorner(row:j.Json)->t.Corner {
    let uv=refs.items(d.get(row,"uv")).map(fn(v)=>d.number(v));
    return t.Corner{id:d.text(row,"id"),vertex:d.text(row,"vertex"),uv:k.UV{x:uv.at_or(0,0f64),y:uv.at_or(1,0f64)},
        pinned:d.get(row,"uvPinned")==j.boolean(true)};
}
fn readFace(row:j.Json)->t.Face {
    return t.Face{id:d.text(row,"id"),material:d.text(row,"material"),corners:refs.items(d.get(row,"corners")).map(fn(c)=>readCorner(c))};
}
pub fn restore(raw:j.Json)->Result<t.Mesh,String> {
    let vs=refs.items(d.get(raw,"vertices")).map(fn(v)=>readVertex(v));
    let fs=refs.items(d.get(raw,"faces")).map(fn(f)=>readFace(f));
    let next=t.createWithEdges(d.text(raw,"id"),vs,fs,refs.items(d.get(raw,"edges")))?;
    // Refuse unsupported channels rather than dropping authored data on save.
    if snapshot(next)!=raw {return Err("Unsupported or inconsistent topology snapshot");}
    return Ok(next);
}
fn rows(s:d.Editor)->j.Json {return props.mapAt(d.get(s.current,"environment"),"topologyMeshes");}
fn selections(s:d.Editor)->j.Json {return props.mapAt(s.current,"topologySelections");}
fn checked(m:t.Mesh,pick:t.Pick)->Result<t.Pick,String> {
    return t.select(m,t.Query{..t.query(pick.domain),ids:Some(pick.ids)});
}
pub fn open(s:d.Editor,key:String)->Result<State,String> {
    let mesh=restore(d.get(d.get(rows(s),key),"document"))?;
    let saved=d.get(selections(s),key);
    let pick=readSelection(mesh,saved,rev.revision(mesh))?;
    return Ok(State{mesh:mesh,pick:pick});
}
fn put(row:j.Json,key:String,value:j.Json)->j.Json {return d.overlay(row,[d.member(key,value)]);}
fn update(s:d.Editor,key:String,mesh:t.Mesh,pick:t.Pick)->d.Editor {
    let row=put(props.mapAt(rows(s),key),"document",snapshot(mesh));
    let env=put(d.get(s.current,"environment"),"topologyMeshes",put(rows(s),key,row));
    let saved=selection(mesh,pick,rev.revision(mesh));
    let metadata=[d.member("environment",env),d.member("topologySelections",put(selections(s),key,saved))];
    let draft=if s.label=="" {d.begin(s,"Edit topology")} else {s};
    let next=d.stage(draft,d.Patch{metadata:metadata,upserts:[],removed:[]});
    return if s.label=="" {d.commit(next)} else {next};
}
pub fn save(s:d.Editor,key:String,prior:Option<t.Mesh>,next:t.Mesh,pick:t.Pick)->Result<d.Editor,String> {
    let table=rows(s);
    if props.blank(key) || !d.object(table) || (!d.has(table,key) && length(d.fields(table))>=32) {
        return Err("Scene topologyMeshes needs a map of up to 32 editable meshes");
    }
    let current=d.get(table,key);
    if !prior.fold(fn(m)=>snapshot(m)==d.get(current,"document") && m.id==next.id,fn(u)=>!d.has(table,key)) {
        return Err("Stale topology edit");
    }
    if d.has(table,key) && !refs.only(current,["document","part","label","materials"]) {
        return Err("Topology dependencies require correspondence review");
    }
    let selected=checked(next,pick)?;
    let edited=update(s,key,next,selected);
    if edited.error!="" {return Err(edited.error);}
    return Ok(edited);
}

fn selection(mesh:t.Mesh,pick:t.Pick,revision:String)->j.Json {
    return j.object([text("format","ink-studio/mesh-selection"),d.member("version",num(1f64)),text("mesh",mesh.id),
        text("revision",revision),text("domain",pick.domain),d.member("ids",j.array(pick.ids.map(fn(id)=>j.text(id))))]);
}
fn invalid()->String {return "Use a saved selection for the same topology revision and domain";}
fn readSelection(mesh:t.Mesh,saved:j.Json,revision:String)->Result<t.Pick,String> {
    if d.text(saved,"format")!="ink-studio/mesh-selection" || d.number(d.get(saved,"version"))!=1f64 ||
        d.text(saved,"mesh")!=mesh.id || d.text(saved,"revision")!=revision || !refs.array(d.get(saved,"ids")) {return Err(invalid());}
    let ids=refs.items(d.get(saved,"ids")).map(fn(v)=>j.as_text(v).fold(fn(id)=>id,fn(e)=>""));
    return checked(mesh,t.Pick{domain:d.text(saved,"domain"),ids:ids});
}
fn evaluate(mesh:t.Mesh,q:t.Query,prior:t.Pick,operation:String)->Result<t.Pick,String> {
    let domain=if q.domain=="" {prior.domain} else {q.domain};
    let hasIds=q.ids.fold(fn(v)=>true,fn(e)=>false);
    if prior.domain!=domain || (operation=="" && hasIds) {return Err(invalid());}
    if operation=="" {return t.select(mesh,t.Query{..q,domain:domain,ids:Some(prior.ids)});}
    if !t.contains(["replace","add","subtract","invert"],operation) || (operation=="invert" && hasIds) ||
        ((operation=="add" || operation=="subtract") && !hasIds) {return Err(operationError());}
    return t.combine(mesh,t.Query{..q,domain:domain},prior.ids,operation);
}
fn operationError()->String {return "Add and subtract need a saved selection and a region or IDs. Invert needs a saved selection";}
pub fn select(mesh:t.Mesh,q:t.Query,from:Option<j.Json>,operation:String)->Result<j.Json,String> {
    let revision=rev.revision(mesh);
    let supplied=from.fold(fn(v)=>true,fn(e)=>false);
    if supplied {
        let prior=readSelection(mesh,from.fold(fn(v)=>v,fn(e)=>j.null()),revision)?;
        let combined=evaluate(mesh,q,prior,operation)?;
        return Ok(selection(mesh,combined,revision));
    }
    if operation!="" && operation!="replace" {return Err(operationError());}
    let selected=t.combine(mesh,q,[],operation)?;
    return Ok(selection(mesh,selected,revision));
}

fn inspectedEdge(e:t.Boundary)->j.Json {
    let fields=[text("id",e.id)].concat(attr.fields(attr.Settings{smooth:e.smooth,crease:e.crease,seam:e.uvSeam,layouts:e.uvSeams}));
    let ends=d.member("vertices",j.array(e.vertices.map(fn(id)=>j.text(id))));
    let uses=e.uses.map(fn(u)=>j.object([text("face",u.face),text("from",u.from),text("to",u.to)]));
    return j.object(fields.concat([ends,d.member("uses",j.array(uses))]));
}
pub fn inspect(mesh:t.Mesh)->j.Json {
    let report=t.inspect(mesh);
    return j.object([text("id",report.id),d.member("vertices",num(f64_from_u32(report.vertices))),
        d.member("faces",num(f64_from_u32(report.faces))),d.member("triangles",num(f64_from_u32(report.triangles))),
        d.member("edges",j.array(report.edges.map(fn(e)=>inspectedEdge(e))))]);
}
// Open and check the saved selection against the pre-edit revision. Rebind
// the surviving IDs to the new revision in the same history transaction.
pub fn apply(s:d.Editor,key:String,patch:t.Patch,edges:List<j.Json>,query:t.Query,operation:String)->Result<d.Editor,String> {
    let before=open(s,key)?;
    let pick=evaluate(before.mesh,query,before.pick,operation)?;
    let next=t.editWithEdges(before.mesh,patch,edges)?;
    return save(s,key,Some(before.mesh),next,pick);
}
