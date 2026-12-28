module StudioAuthorTopology;
import "std:json" as j;
import "portauthor_edge_settings.ink" as attr;
import "rig.ink" as r;
import "geometry_math.ink" as math;
import "portmesh_core.ink" as k;
import "portauthor_document.ink" as d;
import "portauthor_properties.ink" as props;
import "portauthor_references.ink" as refs;
import "portauthor_records.ink" as bytes;

// Keep identity on corners, not on the duplicated vertices of a render mesh.
record Vertex {id:String,position:r.Point,}
record Corner {id:String,vertex:String,uv:k.UV,pinned:Bool,}
record Face {id:String,material:String,corners:List<Corner>,}
record Use {face:u32,first:Corner,last:Corner,}
record Edge {id:String,a:String,b:String,smooth:Option<Bool>,crease:Option<f64>,seam:Bool,uvSeams:List<u32>,uses:List<Use>,}
record Mesh {id:String,vertices:List<Vertex>,edges:List<Edge>,faces:List<Face>,}
record Link {face:String,from:String,to:String,}
record Boundary {id:String,vertices:List<String>,smooth:Option<Bool>,crease:Option<f64>,uvSeam:Bool,uvSeams:List<u32>,uses:List<Link>,}
record Inspection {id:String,vertices:u32,faces:u32,triangles:u32,edges:List<Boundary>,}
fn slot(keys:List<String>,key:String)->u32 {return refs.slot(keys,key);}
fn contains(keys:List<String>,key:String)->Bool {return slot(keys,key)<length(keys);}
fn vertexIds(rows:List<Vertex>)->List<String> {return rows.map(fn(v)=>v.id);}
fn faceIds(rows:List<Face>)->List<String> {return rows.map(fn(f)=>f.id);}
fn edgeIds(rows:List<Edge>)->List<String> {return rows.map(fn(e)=>e.id);}
fn unique(keys:List<String>)->Bool {
    return foldl(keys,true,fn(id)=>fn(valid)=>valid && !props.blank(id) && length(keys.filter(fn(item)=>item==id))==1);
}
// UTF-16 orders supplementary characters after U+D7FF and before U+E000.
// UTF-8 already has the right order within each of those ranges.
fn rank(c:u32)->u32 {return if c==238 || c==239 {c+16} else {c};}
fn before(a:String,b:String)->Bool {
    let n=string_byte_len(a);
    let m=string_byte_len(b);
    let i:u32=repeat_until(if n<m {n} else {m},0,fn(i)=>bytes.byteAt(a,i)!=bytes.byteAt(b,i),fn(i)=>fn(item)=>item+1);
    return i<m && (i==n || rank(bytes.byteAt(a,i))<rank(bytes.byteAt(b,i)));
}
fn ordered(ids:List<String>)->List<String> {
    var rows:Buffer<String>=buffer_fill(length(ids),"");
    for id in ids {rows=rows.set(length(ids.filter(fn(item)=>before(item,id))),id);}
    return rows.freeze();
}
pub fn edgeId(a:String,b:String)->String {
    return string_concat("edge/",if before(a,b) {d.slot(a,b)} else {d.slot(b,a)});
}
fn emptyCorner()->Corner {return Corner{id:"",vertex:"",uv:k.UV{x:0f64,y:0f64},pinned:false};}
fn at(face:Face,i:u32)->Corner {return face.corners.at_or(i,emptyCorner());}
fn point(vertices:List<Vertex>,id:String)->r.Point {
    return vertices.at_or(slot(vertexIds(vertices),id),Vertex{id:"",position:r.zero()}).position;
}
fn points(vertices:List<Vertex>,f:Face)->List<r.Point> {return f.corners.map(fn(c)=>point(vertices,c.vertex));}
fn normal(vertices:List<Vertex>,f:Face)->r.Point {
    let ps=points(vertices,f);
    return k.direction(k.polygon(ps,ps.at_or(0,r.zero())));
}
fn validUV(v:k.UV)->Bool {return v.x>=0f64 && v.x<=1f64 && v.y>=0f64 && v.y<=1f64;}
fn faceError(f:Face,vs:List<Vertex>,seen:List<String>)->String {
    let n=length(f.corners);
    let prefix=string_concat("Face ",f.id);
    if props.blank(f.material) || n<3 || n>128 {return string_concat(prefix," needs a material ID and 3 to 128 corners");}
    let ids=vertexIds(vs);
    if !unique(f.corners.map(fn(c)=>c.vertex)) || !unique(f.corners.map(fn(c)=>c.id)) ||
        length(f.corners.filter(fn(c)=>!validUV(c.uv) || !contains(ids,c.vertex) || contains(seen,c.id)))>0 {
        return string_concat(prefix," needs unique corners, distinct existing vertices and normalized UV pairs with optional boolean pins");
    }
    if k.tessellate(points(vs,f).map(fn(p)=>math.f32Point(p)),4).error!=0 {return string_concat(prefix," needs a simple polygon with nonzero area");}
    return "";
}
fn check(vs:List<Vertex>,fs:List<Face>)->String {
    if !unique(vertexIds(vs)) {return "Vertices need unique nonempty IDs";}
    if !unique(faceIds(fs)) {return "Faces need unique nonempty IDs";}
    var error:String="";
    for v in vs {
        let p=math.f32Point(v.position);
        if error=="" && (!is_finite(p.x) || !is_finite(p.y) || !is_finite(p.z)) {error=string_concat("Vertex ",string_concat(v.id," needs a finite XYZ position"));}
    }
    var seen:List<String>=[];
    var count:u32=0;
    for f in fs {
        if error=="" {error=faceError(f,vs,seen);}
        if error=="" {
            count=count+length(f.corners)-2;
            if count>250000 {error="Mesh topology exceeds the render triangle budget";}
            seen=seen.concat(f.corners.map(fn(c)=>c.id));
        }
    }
    return error;
}
fn sides(f:Face,i:u32)->List<Use> {
    return f.corners.map_indexed(fn(n)=>fn(c)=>Use{face:i,first:c,last:at(f,if n+1==length(f.corners) {0} else {n+1})});
}
fn makeEdge(use:Use,old:List<Edge>)->Edge {
    let x=use.first.vertex;
    let y=use.last.vertex;
    let a=if before(x,y) {x} else {y};
    let b=if a==x {y} else {x};
    let base=Edge{id:edgeId(a,b),a:a,b:b,smooth:None,crease:None,seam:false,uvSeams:[],uses:[]};
    let prev=old.filter(fn(e)=>e.a==a && e.b==b).at_or(0,base);
    return Edge{..prev,uses:[use]};
}
fn boundaries(fs:List<Face>,old:List<Edge>)->List<Edge> {
    var rows:List<Edge>=[];
    var i:u32=0;
    for f in fs {
        for use in sides(f,i) {
            let e=makeEdge(use,old);
            if length(rows.filter(fn(v)=>v.a==e.a && v.b==e.b))==0 {rows=rows.concat([e]);}
            else {rows=rows.map(fn(row)=>if row.a==e.a && row.b==e.b {Edge{..row,uses:row.uses.concat([use])}} else {row});}
        }
        i=i+1;
    }
    return rows;
}
fn build(id:String,vs:List<Vertex>,fs:List<Face>,old:List<Edge>)->Result<Mesh,String> {
    if props.blank(id) {return Err("Use a version 1 mesh topology document with a mesh ID");}
    let error=check(vs,fs);
    if error!="" {return Err(error);}
    let edges=boundaries(fs,old);
    if !unique(edgeIds(edges)) {return Err("Edges need unique nonempty IDs");}
    return Ok(Mesh{id:id,vertices:vs,faces:fs,edges:edges});
}
pub fn create(id:String,vertices:List<Vertex>,faces:List<Face>)->Result<Mesh,String> {return build(id,vertices,faces,[]);}
fn boundary(edge:Edge,faces:List<String>)->Boundary {
    let uses=edge.uses.map(fn(u)=>Link{face:faces.at_or(u.face,""),from:u.first.id,to:u.last.id});
    return Boundary{id:edge.id,vertices:[edge.a,edge.b],smooth:edge.smooth,crease:edge.crease,
        uvSeam:edge.seam,uvSeams:edge.uvSeams,uses:uses};
}
pub fn inspect(mesh:Mesh)->Inspection {
    let count:u32=foldl(mesh.faces,0,fn(f)=>fn(total)=>total+length(f.corners)-2);
    let faces=faceIds(mesh.faces);
    return Inspection{id:mesh.id,vertices:length(mesh.vertices),faces:length(mesh.faces),triangles:count,
        edges:mesh.edges.map(fn(e)=>boundary(e,faces))};
}
record Seam {id:String,enabled:Bool,}
record Patch {vertices:List<Vertex>,faces:List<Face>,removeVertices:List<String>,removeFaces:List<String>,seams:List<Seam>,}
pub fn patch()->Patch {return Patch{vertices:[],faces:[],removeVertices:[],removeFaces:[],seams:[]};}
fn applyOrder(ids:List<String>,updates:List<String>,removed:List<String>,label:String)->Result<List<u32>,String> {
    if !unique(updates) {return Err(string_concat("Updated ",string_concat(label," need unique nonempty IDs")));}
    let order=k.editOrder(length(ids),updates.map(fn(id)=>slot(ids,id)),removed.map(fn(id)=>slot(ids,id)));
    if order.error!=0 {
        let tail=string_concat(" ID ",removed.at_or(order.error-1,""));
        return Err(string_concat("Unknown or conflicting ",string_concat(label,tail)));
    }
    return Ok(order.order);
}
fn seams(mesh:Mesh,old:List<Edge>,changes:List<Seam>)->Result<Mesh,String> {
    if !unique(changes.map(fn(s)=>s.id)) {return Err("Updated edges need unique nonempty IDs");}
    let known=edgeIds(old).concat(edgeIds(mesh.edges));
    let unknown=changes.filter(fn(s)=>!contains(known,s.id));
    if length(unknown)>0 {return Err(string_concat("No retained or newly created edge ",unknown.at_or(0,Seam{id:"",enabled:false}).id));}
    var rows:List<Edge>=mesh.edges;
    for change in changes {rows=rows.map(fn(e)=>if e.id==change.id {Edge{..e,seam:change.enabled}} else {e});}
    return Ok(Mesh{..mesh,edges:rows});
}
pub fn edit(m:Mesh,p:Patch)->Result<Mesh,String> {
    let fs=applyOrder(faceIds(m.faces),faceIds(p.faces),p.removeFaces,"faces")?;
    let vs=applyOrder(vertexIds(m.vertices),vertexIds(p.vertices),p.removeVertices,"vertices")?;
    let allV=m.vertices.concat(p.vertices);
    let allF=m.faces.concat(p.faces);
    let vertices=vs.map(fn(i)=>allV.at_or(i,Vertex{id:"",position:r.zero()}));
    let faces=fs.map(fn(i)=>allF.at_or(i,Face{id:"",material:"",corners:[]}));
    let next=build(m.id,vertices,faces,m.edges)?;
    return seams(next,m.edges,p.seams);
}

record Pick {domain:String,ids:List<String>,}
record Query {domain:String,ids:Option<List<String>>,traverse:String,convert:String,all:Bool,
    grow:u32,shrink:u32,angle:f64,seam:Option<Bool>,materials:List<String>,facing:String,tolerance:f64,crease:Bool,lo:f64,hi:f64,}
pub fn query(domain:String)->Query {
    return Query{domain:domain,ids:None,traverse:"",convert:"",all:false,grow:0,shrink:0,angle:0f64,seam:None,materials:[],facing:"",tolerance:0f64,crease:false,lo:0f64,hi:180f64};
}
fn domains()->List<String> {return ["vertices","edges","faces"];}
fn ids(m:Mesh,domain:u32)->List<String> {
    return if domain==0 {vertexIds(m.vertices)} else {if domain==1 {edgeIds(m.edges)} else {faceIds(m.faces)}};
}
fn graph(m:Mesh)->k.Relations {
    let vs=vertexIds(m.vertices);
    let ev=m.edges.map(fn(e)=>[slot(vs,e.a),slot(vs,e.b)]);
    let fv=m.faces.map(fn(f)=>f.corners.map(fn(c)=>slot(vs,c.vertex)));
    let ef=m.edges.map(fn(e)=>e.uses.map(fn(u)=>u.face));
    return k.relations(length(vs),ev,fv,ef);
}
fn selectionEdge(e:Edge)->k.SelectionEdge {
    let sides=e.uses.map(fn(u)=>k.UVSide{a:u.first.uv,b:u.last.uv,flip:u.first.vertex!=e.a});
    return k.SelectionEdge{seam:e.seam,sides:sides};
}
fn directions()->List<String> {return ["+x","-x","+y","-y","+z","-z"];}
fn axis(name:String)->r.Point {
    let i=slot(directions(),name);
    let value=if rem_or(i,2,0)==0 {1f64} else {-1f64};
    return r.point(if i<2 {value} else {0f64},if i>=2 && i<4 {value} else {0f64},if i>=4 {value} else {0f64});
}
fn selected(m:Mesh,q:Query,request:k.SelectionQuery)->Pick {
    let keys=ids(m,request.target);
    let materials:List<Bool>=if length(q.materials)==0 {[]} else {m.faces.map(fn(f)=>contains(q.materials,f.material))};
    let filter=k.ComponentFilter{visible:[],groups:[],materials:materials,direction:axis(q.facing),cosine:k.axisCos(q.tolerance),
        facing:q.facing!="",crease:q.crease,lo:q.lo,hi:q.hi,seams:q.seam.fold(fn(v)=>if v {2} else {1},fn(u)=>0)};
    let normals=m.faces.map(fn(f)=>normal(m.vertices,f));
    let result=k.selectComponents(graph(m),request,filter,normals,m.edges.map(fn(e)=>selectionEdge(e)));
    return Pick{domain:domains().at_or(request.target,""),ids:ordered(result.map(fn(i)=>keys.at_or(i,"")))};
}
pub fn select(m:Mesh,q:Query)->Result<Pick,String> {
    return combine(m,q,[],"");
}
fn filterError(q:Query,domain:u32)->String {
    if q.facing!="" && (domain!=2 || !contains(directions(),q.facing) || !k.validDegrees(q.tolerance)) {
        return "A facing filter needs faces, a signed axis, and a tolerance from 0 to 180 degrees";
    }
    if length(q.materials.filter(fn(id)=>props.blank(id)))>0 {return "Material filters need one or more material IDs";}
    if q.crease && (!k.validDegrees(q.lo) || !k.validDegrees(q.hi) || q.lo>q.hi) {return "Crease angles must range from 0 to 180 degrees";}
    return "";
}
fn combine(m:Mesh,q:Query,base:List<String>,operation:String)->Result<Pick,String> {
    let mode=slot(["","loop","ring","boundary","island","open-edges","normal-patch"],q.traverse);
    let domain=slot(domains(),q.domain);
    let next:u32=if mode==3 && domain==2 {1} else {domain};
    let target=if q.convert=="" {next} else {slot(domains(),q.convert)};
    if domain>2 || target>2 {return Err("Choose vertices, edges or faces and an optional conversion match");}
    if mode>6 {return Err("Unknown mesh selection traversal");}
    if mode==5 && domain!=1 {return Err("Connected open edges need the edge domain");}
    let seeded=q.ids.fold(fn(v)=>true,fn(u)=>false);
    if mode==6 && (domain!=2 || !seeded || !k.validDegrees(q.angle)) {return Err("A normal patch needs face seeds and normalAngle from 0 to 180 degrees");}
    if q.grow>128 || q.shrink>128 {return Err("Grow and shrink need 0 to 128 steps");}
    if ((mode==1 || mode==2) && (domain!=1 || !seeded)) || (mode==3 && domain==0) {
        return Err("Loop and ring traversal need edge seeds, and boundaries need an edge or face domain");
    }
    let filterDomain=if operation!="" {domain} else {if q.facing!="" && next==2 {next} else {target}};
    let issue=filterError(q,filterDomain);
    if issue!="" {return Err(issue);}
    return execute(m,q,base,operation,domain,target,mode);
}
fn execute(m:Mesh,q:Query,base:List<String>,operation:String,domain:u32,target:u32,mode:u32)->Result<Pick,String> {
    let keys=ids(m,domain);
    let seeds=q.ids.fold(fn(v)=>v,fn(u)=>keys);
    let unknown=base.concat(seeds).filter(fn(id)=>!contains(keys,id));
    if length(unknown)>0 {return Err(string_concat("Unknown mesh component ",unknown.at_or(0,"")));}
    let query=k.SelectionQuery{domain:domain,target:target,mode:mode,operation:if operation=="" {0} else {slot(["replace","add","subtract","invert"],operation)},grow:q.grow,shrink:q.shrink,
        all:q.all,before:operation!="",angle:q.angle,base:keys.map(fn(id)=>contains(base,id)),seed:keys.map(fn(id)=>contains(seeds,id))};
    return Ok(selected(m,q,query));
}

fn corners(m:Mesh)->List<String> {
    var out:Buffer<String>=Buffer.empty();
    for f in m.faces {for c in f.corners {out=out.push(c.id);}}
    return out.freeze();
}
fn pins(f:Face,ids:List<String>,pinned:Bool)->Face {
    return Face{..f,corners:f.corners.map(fn(c)=>if contains(ids,c.id) {Corner{..c,pinned:pinned}} else {c})};
}
pub fn pin(m:Mesh,ids:List<String>,pinned:Bool)->Result<Mesh,String> {
    if length(ids)==0 {return Err("Choose at least one UV corners target");}
    let all=corners(m);
    if length(ids.filter(fn(id)=>!contains(all,id)))>0 {return Err("Choose existing UV corners by their stable IDs");}
    // Pinning leaves incidence unchanged, but retained edge uses contain corners.
    return edit(m,Patch{..patch(),faces:m.faces.map(fn(f)=>pins(f,ids,pinned))});
}
fn cuttable(m:Mesh,e:Edge)->Bool {
    if length(e.uses)!=2 {return false;}
    let material=e.uses.map(fn(u)=>m.faces.at_or(u.face,Face{id:"",material:"",corners:[]}).material);
    return material.at_or(0,"")==material.at_or(1,"");
}
pub fn cut(m:Mesh,ids:List<String>)->Result<Mesh,String> {
    if length(ids)==0 {return Err("Choose at least one UV edges target");}
    let keys=edgeIds(m.edges);
    if length(ids.filter(fn(id)=>!contains(keys,id)))>0 {return Err("Choose existing UV edges by their stable IDs");}
    let selected=m.edges.filter(fn(e)=>contains(ids,e.id));
    if length(selected.filter(fn(e)=>!cuttable(m,e)))>0 {return Err("Cut and stitch need two-sided manifold edges on one material sheet");}
    return edit(m,Patch{..patch(),seams:selected.map(fn(e)=>Seam{id:e.id,enabled:true})});
}

fn edgeSpec(row:j.Json)->Result<Edge,String> {
    let id=d.text(row,"id");
    let pair=refs.items(d.get(row,"vertices")).map(fn(v)=>j.as_text(v).fold(fn(s)=>s,fn(e)=>""));
    if length(pair)!=2 || !unique(pair) {return Err(string_concat("Edge ",string_concat(id," needs two distinct vertex IDs")));}
    let settings=attr.settings(row,false)?;
    let ends=ordered(pair);
    return Ok(Edge{id:id,a:ends.at_or(0,""),b:ends.at_or(1,""),smooth:settings.smooth,crease:settings.crease,seam:settings.seam,uvSeams:settings.layouts,uses:[]});
}
fn specs(rows:List<j.Json>)->Result<List<Edge>,String> {
    if !unique(rows.map(fn(row)=>d.text(row,"id"))) {return Err("Edges need unique nonempty IDs");}
    var authored:List<Edge>=[];
    var error:String="";
    for row in rows {
        if error=="" {
            let parsed=edgeSpec(row);
            error=parsed.fold(fn(e)=>"",fn(reason)=>reason);
            let add:List<Edge>=parsed.fold(fn(e)=>[e],fn(reason)=>[]);
            for e in add {
                if length(authored.filter(fn(v)=>v.a==e.a && v.b==e.b))>0 {error=string_concat("Duplicate edge endpoints for ",e.id);}
                authored=authored.concat([e]);
            }
        }
    }
    if error!="" {return Err(error);}
    return Ok(authored);
}
pub fn createWithEdges(id:String,vs:List<Vertex>,fs:List<Face>,rows:List<j.Json>)->Result<Mesh,String> {
    let authored=specs(rows)?;
    let m=build(id,vs,fs,authored)?;
    return checkAuthored(m,authored);
}
fn checkAuthored(m:Mesh,authored:List<Edge>)->Result<Mesh,String> {
    var error:String="";
    for edge in authored {
        if error=="" && length(m.edges.filter(fn(e)=>edge.a==e.a && edge.b==e.b))==0 {
            error=string_concat("Edge ",string_concat(edge.id," is not a polygon boundary"));
        }
    }
    if error!="" {return Err(error);}
    return Ok(m);
}
fn edgeSettings(e:Edge)->attr.Settings {
    return attr.Settings{smooth:e.smooth,crease:e.crease,seam:e.seam,layouts:e.uvSeams};
}
fn updateSetting(e:Edge,row:j.Json)->Result<Edge,String> {
    let combined=d.overlay(j.object(attr.fields(edgeSettings(e))),d.fields(row));
    let settings=attr.settings(combined,true)?;
    return Ok(Edge{..e,smooth:settings.smooth,crease:settings.crease,seam:settings.seam,uvSeams:settings.layouts});
}
pub fn editWithEdges(m:Mesh,p:Patch,rows:List<j.Json>)->Result<Mesh,String> {
    let changes=rows.map(fn(row)=>d.text(row,"id"));
    if !unique(changes) {return Err("Updated edges need unique nonempty IDs");}
    let next=edit(m,p)?;
    return changeEdges(m,next,rows);
}
fn changeEdges(m:Mesh,next:Mesh,rows:List<j.Json>)->Result<Mesh,String> {
    let known=edgeIds(m.edges).concat(edgeIds(next.edges));
    let candidates=next.edges.concat(m.edges);
    var edges:List<Edge>=next.edges;
    var error:String="";
    for row in rows {
        let id=d.text(row,"id");
        if error=="" {
            if !refs.only(row,["id","smooth","crease","uvSeam","uvSeams"]) {
                error=string_concat("Update smooth, crease, or UV seam on a retained edge ",id);
            } else {
                if !contains(known,id) {error=string_concat("No retained or newly created edge ",id);}
                let result=replaceEdge(candidates,edges,id,row);
                if error=="" {error=result.fold(fn(v)=>"",fn(reason)=>reason);}
                edges=result.fold(fn(v)=>v,fn(e)=>edges);
            }
        }
    }
    if error!="" {return Err(error);}
    return Ok(Mesh{..next,edges:edges});
}

fn replaceEdge(candidates:List<Edge>,edges:List<Edge>,id:String,row:j.Json)->Result<List<Edge>,String> {
    var result:List<Edge>=edges;
    var error:String="";
    for e in candidates.filter(fn(v)=>v.id==id).take(1) {
        let revised=updateSetting(e,row);
        error=revised.fold(fn(v)=>"",fn(reason)=>reason);
        let updated=revised.fold(fn(v)=>v,fn(reason)=>e);
        result=edges.map(fn(v)=>if v.id==id {updated} else {v});
    }
    if error!="" {return Err(error);}
    return Ok(result);
}
