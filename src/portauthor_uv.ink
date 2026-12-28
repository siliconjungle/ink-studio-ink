module Studio.AuthorUV;
import "portauthor_topology.ink" as t;
import "portauthor_document.ink" as d;
import "portauthor_mesh_revision.ink" as rev;
import "portmesh_core.ink" as k;
import "geometry_interchange.ink" as io;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as math;
import "rig.ink" as r;

record Triangle {face:String,corners:List<String>,}
record Import {id:String,points:List<r.Point>,indices:List<u32>,uvs:List<k.UV>,materials:List<String>,cuts:List<List<u32>>,join:Bool,}
pub fn input(id:String,points:List<r.Point>,indices:List<u32>,uvs:List<k.UV>)->Import {
    return Import{id:id,points:points,indices:indices,uvs:uvs,materials:[],cuts:[],join:false};
}
fn name(prefix:String,i:u32)->String {return string_concat(prefix,d.token(f64_from_u32(i)));}
fn unique(ids:List<String>)->List<String> {
    var out:List<String>=[];
    for id in ids {if !t.contains(out,id) {out=out.concat([id]);}}
    return t.ordered(out);
}
fn aliases(points:List<r.Point>,join:Bool)->List<String> {
    if !join {return p.indices(length(points)).map(fn(i)=>name("v/",i));}
    return points.map(fn(q)=>name("v/",repeat_until(length(points),0,fn(i)=>points.at_or(i,r.zero())==q,fn(i)=>fn(n)=>i+1)));
}
fn makeFace(a:Import,ids:List<String>,i:u32)->t.Face {
    let prefix=string_concat(name("c/",i),"/");
    let corners=p.indices(3).map(fn(j)=>t.Corner{id:name(prefix,j),vertex:ids.at_or(a.indices.at_or(3*i+j,0),""),
        uv:k.uvAt(a.uvs,3*i+j),pinned:false});
    return t.Face{id:name("f/",i),material:a.materials.at_or(i,"default"),corners:corners};
}
fn importedCuts(ids:List<String>,cuts:List<List<u32>>)->Result<List<t.Seam>,String> {
    var keys:List<String>=[];
    var ok:Bool=true;
    for pair in cuts {
        let a=ids.at_or(pair.at_or(0,0),"");
        let b=ids.at_or(pair.at_or(1,0),"");
        ok=ok&&length(pair)==2&&a!=""&&b!=""&&a!=b;
        keys=keys.concat([t.edgeId(a,b)]);
    }
    if !ok {return Err("Imported UV seams need distinct physical endpoints");}
    return Ok(unique(keys).map(fn(id)=>t.Seam{id:id,enabled:true}));
}
pub fn fromTriangles(a:Import)->Result<t.Mesh,String> {
    let n=quot_or(length(a.indices),3,0);
    if n==0||length(a.points)>260000||n>250000||length(a.indices)!=3*n||length(a.uvs)!=3*n||
        (length(a.materials)!=0&&length(a.materials)!=n)||!foldl(a.points,true,fn(q)=>fn(ok)=>ok&&math.largest(q)<=1e6f64) {
        return Err("Expected bounded indexed triangles with normalized UVs and matching material groups");
    }
    let ids=aliases(a.points,a.join);
    let vertices=p.indices(length(ids)).filter(fn(i)=>ids.at_or(i,"")==name("v/",i)).map(fn(i)=>t.Vertex{id:name("v/",i),position:a.points.at_or(i,r.zero())});
    let faces=p.indices(n).map(fn(i)=>makeFace(a,ids,i));
    let m=t.create(a.id,vertices,faces)?;
    if length(a.cuts)==0 {return Ok(m);}
    let cuts=importedCuts(ids,a.cuts)?;
    return t.edit(m,t.Patch{..t.patch(),seams:cuts});
}

record Atlas {material:String,width:u32,height:u32,}
record Corner {id:String,face:String,vertex:String,uv:k.UV,pinned:Bool,weld:String,texel:Option<k.UV>,}
record Side {edge:String,face:String,corners:List<String>,uv:List<k.UV>,texels:List<k.UV>,}
record Edge {id:String,vertices:List<String>,kind:String,authored:Bool,sides:List<Side>,}
record Face {id:String,material:String,island:String,corners:List<String>,edges:List<String>,atlas:Option<Atlas>,}
record Island {id:String,material:String,faces:List<String>,bounds:k.Box,}
record Keys {vertices:List<String>,faces:List<String>,corners:List<String>,edges:List<String>,}
record Layout {bindings:List<io.Binding>,pivot:Option<k.UV>,set:u32,mesh:t.Mesh,revision:String,keys:Keys,table:k.LayoutTable,faces:List<Face>,corners:List<Corner>,edges:List<Edge>,islands:List<Island>,}
pub fn atlas(w:u32,h:u32)->Atlas {return Atlas{material:"",width:w,height:h};}
fn size(sheets:List<Atlas>,material:String)->Option<Atlas> {
    var found:Option<Atlas>=None;
    for a in sheets {if a.material==material||a.material=="" {found=Some(a);}}
    return found;
}
fn texel(x:k.UV,a:Atlas)->k.UV {return k.atlasLocation(x,f64_from_u32(a.width),f64_from_u32(a.height));}
fn emptyFace()->t.Face {return t.Face{id:"",material:"",corners:[]};}
fn side(e:t.Edge,u:t.Use,m:t.Mesh,keys:Keys)->k.LayoutSide {
    let a=t.slot(keys.corners,u.first.id);
    let b=t.slot(keys.corners,u.last.id);
    let owner=t.slot(keys.faces,m.faces.at_or(u.face,emptyFace()).id);
    return if u.first.vertex==e.a {k.LayoutSide{face:owner,a:a,b:b}} else {k.LayoutSide{face:owner,a:b,b:a}};
}
fn link(e:t.Edge,m:t.Mesh,keys:Keys)->k.LayoutEdge {
    let uses=e.uses.map(fn(u)=>side(e,u,m,keys));
    var sides:Buffer<k.LayoutSide>=Buffer.empty();
    for i in p.indices(length(keys.faces)) {
        for x in uses {if x.face==i {sides=sides.push(x);}}
    }
    return k.LayoutEdge{authored:e.seam,sides:sides.freeze()};
}
record Graph {mesh:t.Mesh,keys:Keys,faces:List<t.Face>,owner:List<u32>,points:List<k.UV>,vertex:List<u32>,links:List<k.LayoutEdge>,layout:k.Layout,atlases:List<Atlas>,}
fn graph(m:t.Mesh,sheets:List<Atlas>)->Graph {
    let keys=Keys{vertices:t.ordered(t.vertexIds(m.vertices)),faces:t.ordered(t.faceIds(m.faces)),edges:t.ordered(t.edgeIds(m.edges)),corners:t.ordered(t.corners(m))};
    let fs=keys.faces.map(fn(id)=>m.faces.at_or(t.slot(t.faceIds(m.faces),id),emptyFace()));
    var owner:Buffer<u32>=buffer_fill(length(keys.corners),0);
    var vertices:Buffer<u32>=buffer_fill(length(keys.corners),0);
    var points:Buffer<k.UV>=buffer_fill(length(keys.corners),k.UV{x:0f64,y:0f64});
    for f in fs {
        let face=t.slot(keys.faces,f.id);
        for c in f.corners {
            let i=t.slot(keys.corners,c.id);
            owner=owner.set(i,face);
            vertices=vertices.set(i,t.slot(keys.vertices,c.vertex));
            points=points.set(i,c.uv);
        }
    }
    let uvs=points.freeze();
    let links=m.edges.map(fn(e)=>link(e,m,keys));
    let names=fs.map(fn(f)=>f.material);
    let layout=k.layoutGraph(names.map(fn(id)=>t.slot(names,id)),uvs,links);
    return Graph{mesh:m,keys:keys,faces:fs,owner:owner.freeze(),points:uvs,vertex:vertices.freeze(),links:links,layout:layout,atlases:sheets};
}
fn island(g:Graph,i:u32)->String {return g.keys.faces.at_or(g.layout.faces.at_or(i,0),"");}
fn islands(g:Graph)->List<Island> {
    var rows:Buffer<Island>=Buffer.empty();
    for i in p.indices(length(g.faces)) {
        if g.layout.faces.at_or(i,0)==i {
            let ids=p.indices(length(g.faces)).filter(fn(j)=>g.layout.faces.at_or(j,0)==i);
            let points=p.indices(length(g.owner)).filter(fn(j)=>g.layout.faces.at_or(g.owner.at_or(j,0),0)==i);
            rows=rows.push(Island{id:island(g,i),material:g.faces.at_or(i,emptyFace()).material,faces:ids.map(fn(j)=>g.keys.faces.at_or(j,"")),
                bounds:k.layoutBounds(points.map(fn(j)=>k.uvAt(g.points,j)))});
        }
    }
    return rows.freeze();
}
fn edgeSide(g:Graph,id:String,s:k.LayoutSide)->Side {
    let f=g.faces.at_or(s.face,emptyFace());
    let uv=[k.uvAt(g.points,s.a),k.uvAt(g.points,s.b)];
    let a=size(g.atlases,f.material);
    return Side{edge:id,face:f.id,corners:[g.keys.corners.at_or(s.a,""),g.keys.corners.at_or(s.b,"")],uv:uv,
        texels:a.fold(fn(v)=>uv.map(fn(q)=>texel(q,v)),fn(u)=>[])};
}
fn edge(g:Graph,i:u32,e:t.Edge)->Edge {
    let kinds=["boundary","non-manifold","material-boundary","seam","continuous"];
    let link=g.links.at_or(i,k.LayoutEdge{authored:false,sides:[]});
    return Edge{id:e.id,vertices:[e.a,e.b],authored:e.seam,kind:kinds.at_or(g.layout.kinds.at_or(i,0),""),
        sides:link.sides.map(fn(s)=>edgeSide(g,e.id,s))};
}
fn face(g:Graph,i:u32,f:t.Face)->Face {
    let edges=g.mesh.edges.filter(fn(e)=>foldl(e.uses,false,fn(u)=>fn(ok)=>ok||u.face==i));
    return Face{id:f.id,material:f.material,island:island(g,t.slot(g.keys.faces,f.id)),corners:f.corners.map(fn(c)=>c.id),
        edges:t.edgeIds(edges),atlas:size(g.atlases,f.material)};
}
fn corners(g:Graph)->List<Corner> {
    var out:Buffer<Corner>=Buffer.empty();
    for f in g.mesh.faces {
        let a=size(g.atlases,f.material);
        for c in f.corners {
            let root=g.layout.corners.at_or(t.slot(g.keys.corners,c.id),0);
            out=out.push(Corner{id:c.id,face:f.id,vertex:c.vertex,uv:c.uv,pinned:c.pinned,weld:g.keys.corners.at_or(root,""),
                texel:a.map(fn(x)=>texel(c.uv,x))});
        }
    }
    return out.freeze();
}
pub fn inspect(m:t.Mesh,sheets:List<Atlas>)->Result<Layout,String> {
    if !foldl(sheets,true,fn(a)=>fn(ok)=>ok&&a.width>0&&a.height>0) {return Err("UV inspection needs positive atlas dimensions");}
    let x=graph(m,sheets);
    let table=k.LayoutTable{vertexCount:length(m.vertices),island:x.layout.faces,owner:x.owner,vertex:x.vertex,edges:x.links};
    return Ok(Layout{bindings:[],pivot:None,set:0,mesh:m,keys:x.keys,revision:rev.revision(m),table:table,islands:islands(x),corners:corners(x),
        edges:m.edges.map_indexed(fn(i)=>fn(e)=>edge(x,i,e)),faces:m.faces.map_indexed(fn(i)=>fn(f)=>face(x,i,f))});
}
pub fn withAtlases(a:Layout,sheets:List<Atlas>)->Result<Layout,String> {
    let layout=inspect(a.mesh,sheets)?;
    return Ok(Layout{..layout,bindings:a.bindings,set:a.set,pivot:a.pivot,revision:a.revision});
}
pub fn pivot(a:Layout,point:Option<k.UV>)->Result<Layout,String> {
    if !point.fold(fn(q)=>t.validUV(q),fn(n)=>true) {return Err("Expected a normalized UV pivot");}
    return Ok(Layout{..a,pivot:point});
}
pub fn triangles(m:t.Mesh)->Result<List<Triangle>,String> {
    var out:Buffer<Triangle>=Buffer.empty();
    var ok:Bool=true;
    for f in m.faces {
        let cap=k.tessellate(t.points(m.vertices,f),4);
        ok=ok&&cap.error==0;
        for q in cap.faces {out=out.push(Triangle{face:f.id,corners:[t.at(f,q.a).id,t.at(f,q.b).id,t.at(f,q.c).id]});}
    }
    if !ok {return Err("Invalid topology polygon");}
    return Ok(out.freeze());
}

record Restriction {edge:String,face:String,}
record Hit {space:String,status:String,point:k.UV,sheet:Option<Atlas>,candidates:List<String>,faces:List<String>,sides:List<Restriction>,}
record Selection {set:u32,mesh:String,revision:String,domain:String,ids:List<String>,faces:List<String>,islands:List<String>,
    vertices:List<String>,corners:List<String>,edges:List<String>,sides:List<Side>,hit:Option<Hit>,}
fn mode(domain:String)->u32 {return t.slot(["islands","faces","edges","corners"],domain);}
fn names(a:Layout,domain:String)->List<String> {
    if domain=="islands" {return a.islands.map(fn(row)=>row.id);}
    if domain=="faces" {return a.keys.faces;}
    if domain=="edges" {return a.keys.edges;}
    return a.keys.corners;
}
fn allows(rows:List<Restriction>,edge:String,face:String)->Bool {
    return foldl(rows,false,fn(q)=>fn(ok)=>ok||(q.edge==edge&&q.face==face));
}
fn selectedSides(a:Layout,ids:List<String>,limit:Option<List<Restriction>>)->Result<List<Side>,String> {
    var out:Buffer<Side>=Buffer.empty();
    var ok:Bool=true;
    for id in ids {
        let start=out.len();
        for e in a.edges {
            if e.id==id {
                for s in e.sides {
                    if limit.fold(fn(rows)=>allows(rows,id,s.face),fn(u)=>true) {out=out.push(s);}
                }
            }
        }
        ok=ok&&out.len()>start;
    }
    let rows=out.freeze();
    if !ok||limit.fold(fn(q)=>length(q)!=length(rows),fn(u)=>false) {return Err("Choose distinct incident sides for every UV edge");}
    return Ok(rows);
}
fn slots(keys:List<String>,ids:List<String>)->List<u32> {return ids.map(fn(id)=>t.slot(keys,id));}
fn labels(keys:List<String>,ids:List<u32>)->List<String> {return ids.map(fn(i)=>keys.at_or(i,""));}
fn choice(a:Layout,domain:String,ids:List<String>,sides:List<Side>,hit:Option<Hit>)->Selection {
    let keys=a.keys;
    let entries=sides.map(fn(s)=>k.LayoutSide{face:t.slot(keys.faces,s.face),a:t.slot(keys.corners,s.corners.at_or(0,"")),b:t.slot(keys.corners,s.corners.at_or(1,""))});
    let all=if domain=="islands" {keys.faces} else {names(a,domain)};
    let chosen=k.layoutChoice(a.table,mode(domain),slots(all,ids),entries);
    return Selection{set:a.set,mesh:a.mesh.id,revision:a.revision,domain:domain,ids:ids,faces:labels(keys.faces,chosen.faces),islands:labels(keys.faces,chosen.islands),
        corners:labels(keys.corners,chosen.corners),vertices:labels(keys.vertices,chosen.vertices),sides:sides,hit:hit,
        edges:if domain=="edges" {ids} else {t.ordered(labels(t.edgeIds(a.mesh.edges),chosen.edges))}};
}
fn deriveSelection(a:Layout,domain:String,raw:List<String>,limit:Option<List<Restriction>>,hit:Option<Hit>)->Result<Selection,String> {
    let ids=unique(raw);
    let allowed=names(a,domain);
    if mode(domain)>3||!foldl(ids,true,fn(id)=>fn(ok)=>ok&&t.contains(allowed,id)) {return Err("Unknown UV domain or stable ID");}
    if domain=="edges" {
        let sides=selectedSides(a,ids,limit)?;
        return Ok(choice(a,domain,ids,sides,hit));
    }
    return Ok(choice(a,domain,ids,[],hit));
}
pub fn select(a:Layout,domain:String,ids:List<String>)->Result<Selection,String> {
    return deriveSelection(a,domain,ids,None,None);
}
pub fn restore(a:Layout,s:Selection)->Result<Selection,String> {
    if s.revision!=a.revision||s.mesh!=a.mesh.id||s.set!=a.set {return Err("UV selection from another mesh revision");}
    let limit=s.sides.map(fn(x)=>Restriction{edge:x.edge,face:x.face});
    return deriveSelection(a,s.domain,s.ids,Some(limit),s.hit);
}
fn native(domain:String)->String {
    if domain=="corners" {return "vertices";}
    return if domain=="edges" {"edges"} else {"faces"};
}
pub fn toTopologySelection(a:Layout,saved:Selection,domain:String)->Result<t.Pick,String> {
    let s=restore(a,saved)?;
    let target=if domain=="match" {native(s.domain)} else {domain};
    if !t.contains(["vertices","edges","faces"],target) {return Err("Invalid topology domain");}
    let ids=if target=="vertices" {s.vertices} else {if target=="edges" {s.edges} else {s.faces}};
    return t.select(a.mesh,t.Query{..t.query(target),ids:Some(ids)});
}
fn faceIsland(a:Layout,id:String)->String {
    return a.keys.faces.at_or(a.table.island.at_or(t.slot(a.keys.faces,id),0),"");
}
pub fn fromTopology(a:Layout,domain:String,pick:t.Pick,face:String)->Result<Selection,String> {
    let result=convertTopology(a,domain,pick,face)?;
    let faces:List<String>=if face=="" {[]} else {[face]};
    let hit=Hit{space:"topology",status:"",point:k.UV{x:0f64,y:0f64},sheet:None,candidates:[],faces:faces,sides:[]};
    return Ok(Selection{..result,hit:Some(hit)});
}
fn convertTopology(a:Layout,domain:String,pick:t.Pick,face:String)->Result<Selection,String> {
    if native(domain)!=pick.domain||(face!=""&&!t.contains(a.keys.faces,face)) {return Err("Expected matching topology domain and incident face");}
    let chosen=t.select(a.mesh,t.Query{..t.query(pick.domain),ids:Some(pick.ids)})?;
    if domain=="corners" {
        let rows=a.corners.filter(fn(c)=>(face==""||c.face==face)&&t.contains(chosen.ids,c.vertex));
        return select(a,domain,rows.map(fn(c)=>c.id));
    }
    if domain=="edges" {
        if face=="" {return select(a,domain,chosen.ids);}
        let rows=a.edges.filter(fn(e)=>t.contains(chosen.ids,e.id)&&t.contains(e.sides.map(fn(s)=>s.face),face));
        return deriveSelection(a,domain,rows.map(fn(e)=>e.id),Some(rows.map(fn(e)=>Restriction{edge:e.id,face:face})),None);
    }
    let fs=chosen.ids.filter(fn(id)=>face==""||face==id);
    return select(a,domain,if domain=="islands" {fs.map(fn(id)=>faceIsland(a,id))} else {fs});
}

record Pick {domain:String,point:k.UV,pixels:Bool,size:Option<Atlas>,radius:Option<f64>,face:String,material:String,}
pub fn at(domain:String,q:k.UV)->Pick {
    return Pick{domain:domain,point:q,pixels:false,size:None,radius:None,face:"",material:""};
}
fn belongs(f:Face,q:Pick)->Bool {return (q.face==""||f.id==q.face)&&(q.material==""||q.material==f.material);}
fn dimensions(a:Layout,q:Pick)->Result<Option<Atlas>,String> {
    let rows=a.faces.filter(fn(f)=>belongs(f,q));
    if (q.face!=""||q.material!="")&&length(rows)==0 {return Err("Unknown atlas face or material");}
    if !q.pixels {
        if q.size!=None||!t.validUV(q.point) {return Err("Expected a normalized UV pair");}
        return Ok(None);
    }
    var sheet:Option<Atlas>=q.size;
    if sheet==None&&(q.material!=""||q.face!="") {
        for f in rows {sheet=f.atlas;}
    }
    let size=sheet.fold(fn(x)=>x,fn(u)=>atlas(0,0));
    if !(q.point.x>=0f64&&q.point.y>=0f64&&q.point.x<=f64_from_u32(size.width)-1f64&&q.point.y<=f64_from_u32(size.height)-1f64) {
        return Err("Expected an in-bounds atlas texel and dimensions");
    }
    return Ok(sheet);
}
fn coordinate(a:k.UV,sheet:Option<Atlas>)->k.UV {return sheet.fold(fn(x)=>texel(a,x),fn(u)=>a);}
fn vec(q:k.UV)->r.Point {return r.point(q.x,q.y,0f64);}
record Candidate {id:String,face:String,distance:f64,}
fn candidates(a:Layout,q:Pick,sheet:Option<Atlas>,tris:List<Triangle>)->List<Candidate> {
    let faces=a.faces.filter(fn(f)=>belongs(f,q)).map(fn(f)=>f.id);
    let here=vec(q.point);
    if q.domain=="corners" {
        return a.corners.filter(fn(c)=>t.contains(faces,c.face)).map(fn(c)=>Candidate{id:c.id,face:c.face,distance:math.dist(here,vec(coordinate(c.uv,sheet)))});
    }
    var out:Buffer<Candidate>=Buffer.empty();
    if q.domain=="edges" {
        for e in a.edges {
            for s in e.sides {
                if t.contains(faces,s.face) {
                    let x=vec(coordinate(k.uvAt(s.uv,0),sheet));
                    let y=vec(coordinate(k.uvAt(s.uv,1),sheet));
                    out=out.push(Candidate{id:e.id,face:s.face,distance:k.segmentDistance(here,x,y)});
                }
            }
        }
        return out.freeze();
    }
    let thin=sheet.fold(fn(x)=>x.width==1||x.height==1,fn(u)=>false);
    let ids=a.corners.map(fn(c)=>c.id);
    let coords=a.corners.map(fn(c)=>coordinate(c.uv,sheet));
    for tri in tris {
        if t.contains(faces,tri.face) {
            let uv=tri.corners.map(fn(id)=>k.uvAt(coords,t.slot(ids,id)));
            if k.insideLayout(q.point,k.uvAt(uv,0),k.uvAt(uv,1),k.uvAt(uv,2),thin) {
                let id=if q.domain=="faces" {tri.face} else {faceIsland(a,tri.face)};
                out=out.push(Candidate{id:id,face:tri.face,distance:0f64});
            }
        }
    }
    return out.freeze();
}
fn split(a:Layout,id:String)->Bool {return foldl(a.edges,false,fn(e)=>fn(ok)=>ok||(e.id==id&&e.kind!="continuous"));}
fn resolve(a:Layout,q:Pick,sheet:Option<Atlas>,rows:List<Candidate>,reach:f64)->Result<Selection,String> {
    let chosen=k.closestRows(rows.map(fn(row)=>row.distance),reach);
    let tied=chosen.map(fn(i)=>rows.at_or(i,Candidate{id:"",face:"",distance:0f64}));
    let ids=unique(tied.map(fn(row)=>row.id));
    let welds=a.corners.filter(fn(c)=>t.contains(ids,c.id)).map(fn(c)=>c.weld);
    let cut=q.domain=="edges"&&length(ids)==1&&split(a,ids.at_or(0,""));
    let status=k.pickStatus(length(ids),q.domain=="corners"&&length(unique(welds))==1,cut,length(tied));
    let sides=if q.domain=="edges" {tied.map(fn(x)=>Restriction{edge:x.id,face:x.face})} else {[]};
    let hit=Hit{space:"atlas",status:["miss","hit","ambiguous"].at_or(status,""),point:q.point,sheet:sheet,candidates:ids,
        faces:unique(tied.map(fn(x)=>x.face)),sides:sides};
    return deriveSelection(a,q.domain,if status==1 {ids} else {[]},if status==1&&cut {Some(sides)} else {None},Some(hit));
}
pub fn pickAtlas(a:Layout,q:Pick)->Result<Selection,String> {
    let sheet=dimensions(a,q)?;
    let reach=q.radius.fold(fn(v)=>v,fn(u)=>if q.pixels {0.75f64} else {0.015f64});
    let max=sheet.fold(fn(x)=>r.max(f64_from_u32(x.width),f64_from_u32(x.height)),fn(u)=>0.25f64);
    if !(reach>=0f64&&reach<=max) {return Err("Invalid atlas radius");}
    let tris=triangles(a.mesh)?;
    return resolve(a,q,sheet,candidates(a,q,sheet,tris),reach);
}
