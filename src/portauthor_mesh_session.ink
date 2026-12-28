module StudioAuthorMeshSession;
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
    var fields:List<j.Member>=[text("id",e.id)];
    if e.seam {fields=fields.concat([d.member("uvSeam",j.boolean(true))]);}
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
    let mesh=t.create(d.text(raw,"id"),vs,fs)?;
    let cuts=refs.items(d.get(raw,"edges")).filter(fn(e)=>d.get(e,"uvSeam")==j.boolean(true));
    let next=t.seams(mesh,[],cuts.map(fn(e)=>t.Seam{id:d.text(e,"id"),enabled:true}))?;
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
    let ids=refs.items(d.get(saved,"ids")).map(fn(v)=>j.as_text(v).fold(fn(id)=>id,fn(e)=>""));
    let pick=checked(mesh,t.Pick{domain:d.text(saved,"domain"),ids:ids})?;
    return Ok(State{mesh:mesh,pick:pick});
}
fn put(row:j.Json,key:String,value:j.Json)->j.Json {return d.overlay(row,[d.member(key,value)]);}
fn update(s:d.Editor,key:String,mesh:t.Mesh,pick:t.Pick)->d.Editor {
    let row=put(props.mapAt(rows(s),key),"document",snapshot(mesh));
    let env=put(d.get(s.current,"environment"),"topologyMeshes",put(rows(s),key,row));
    let saved=j.object([text("domain",pick.domain),d.member("ids",j.array(pick.ids.map(fn(id)=>j.text(id))))]);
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
