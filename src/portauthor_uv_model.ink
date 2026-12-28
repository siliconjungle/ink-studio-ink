module Studio.AuthorUVModel;
import "portauthor_uv_channels.ink" as chan;
import "portauthor_uv.ink" as u;
import "portauthor_topology.ink" as t;
import "portauthor_uv_solve.ink" as s;
import "portmesh_core.ink" as k;
import "scene_meshes.ink" as scene;
import "scene_mesh.ink" as mesh;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as g;
import "rig.ink" as r;

// Preserve original vertex and triangle IDs through UV splits and material
// sorting. Draw triangles have a separate order from authored triangles.
record Geometry {layouts:List<scene.Layout>,cornerTints:List<f64>,source:mesh.Mesh,materials:List<String>,vertices:List<String>,triangles:List<u.Triangle>,}
record Model {cornerTints:List<f64>,layout:u.Layout,mesh:scene.SceneMesh,vertices:List<String>,triangles:List<u.Triangle>,}
record Key {vertex:String,uv:k.UV,extra:List<k.UV>,}
fn index(keys:List<Key>,q:Key)->u32 {
    return repeat_until(length(keys),0,fn(i)=>keys.at_or(i,q)==q,fn(i)=>fn(n)=>i+1);
}
fn uvList(keys:List<Key>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for key in keys {out=out.push(key.uv.x).push(key.uv.y);}
    return out.freeze();
}
record Packed {keys:List<Key>,indices:List<u32>,}
fn pack(a:u.Layout,tris:List<u.Triangle>,sheets:List<chan.Sheet>)->Packed {
    let ids=a.corners.map(fn(c)=>c.id);
    var keys:List<Key>=[];
    var indices:Buffer<u32>=Buffer.empty();
    for tri in tris {
        for corner in tri.corners {
            let at=t.slot(ids,corner);
            let c=a.corners.at_or(at,s.fallback());
            let extra=sheets.map(fn(q)=>q.layout.corners.at_or(at,s.fallback()).uv);
            let key=Key{vertex:c.vertex,uv:c.uv,extra:extra};
            let i=index(keys,key);
            if i==length(keys) {keys=keys.concat([key]);}
            indices=indices.push(i);
        }
    }
    return Packed{keys:keys,indices:indices.freeze()};
}
fn tintStream(a:u.Layout,tris:List<u.Triangle>,tints:List<List<f64>>)->List<f64> {
    if length(tints)==0 {return [];}
    let ids=a.corners.map(fn(c)=>c.id);
    var out:Buffer<f64>=Buffer.empty();
    var colored:Bool=false;
    for tri in tris {
        for id in tri.corners {
            let row=tints.at_or(t.slot(ids,id),[]);
            for i in p.indices(3) {
                let value=row.at_or(i,1f64);
                colored=colored||value!=1f64;
                out=out.push(value);
            }
        }
    }
    return if colored {out.freeze()} else {[]};
}
fn alternate(keys:List<Key>,i:u32)->List<f64> {
    return uvList(keys.map(fn(q)=>Key{..q,uv:k.uvAt(q.extra,i)}));
}
fn geometry(a:u.Layout,tris:List<u.Triangle>,sheets:List<chan.Sheet>,tints:List<List<f64>>)->Geometry {
    let faces=t.faceIds(a.mesh.faces);
    let names=a.mesh.faces.map(fn(f)=>f.material);
    var materials:List<String>=[];
    var slots:Buffer<u32>=Buffer.empty();
    for tri in tris {
        let name=names.at_or(t.slot(faces,tri.face),"");
        let slot=t.slot(materials,name);
        if slot==length(materials) {materials=materials.concat([name]);}
        slots=slots.push(slot);
    }
    let data=pack(a,tris,sheets);
    let vertices=data.keys.map(fn(q)=>q.vertex);
    let pos=mesh.flatten(vertices.map(fn(id)=>t.point(a.mesh.vertices,id)));
    let source=mesh.make(pos,data.indices,[],slots.freeze(),[]);
    let layouts=sheets.map_indexed(fn(i)=>fn(q)=>scene.Layout{set:q.set,uvs:alternate(data.keys,i)});
    return Geometry{layouts:layouts,cornerTints:tintStream(a,tris,tints),source:mesh.Mesh{..source,uvs:uvList(data.keys)},materials:materials,vertices:vertices,triangles:tris};
}
pub fn triangulate(a:u.Layout)->Result<Geometry,String> {
    let tris=u.triangles(a.mesh)?;
    return Ok(geometry(a,tris,[],[]));
}
pub fn toSceneMesh(a:u.Layout,id:String,object:String,part:Option<String>,materials:List<scene.Material>)->Result<Model,String> {
    let data=triangulate(a)?;
    return build(a,id,object,part,materials,data,[]);
}
pub fn triangulateChannels(doc:chan.Document)->Result<Geometry,String> {
    let tris=u.triangles(doc.base.mesh)?;
    return Ok(geometry(doc.base,tris,doc.sheets,doc.tints));
}
pub fn sceneChannels(doc:chan.Document,id:String,object:String,part:Option<String>,materials:List<scene.Material>)->Result<Model,String> {
    let data=triangulateChannels(doc)?;
    return build(doc.base,id,object,part,materials,data,doc.bindings);
}
fn build(a:u.Layout,id:String,object:String,part:Option<String>,materials:List<scene.Material>,data:Geometry,bindings:List<chan.Binding>)->Result<Model,String> {
    let names=materials.map(fn(m)=>m.id);
    if length(names)>0&&(!t.unique(names)||!foldl(data.materials,true,fn(name)=>fn(ok)=>ok&&t.contains(names,name))) {
        return Err("Expected a definition for each retained material");
    }
    let ordered=data.materials.map(fn(name)=>materials.at_or(t.slot(names,name),scene.solid(name,16777215)));
    let input=scene.Input{..scene.input(id,data.source,ordered),layouts:data.layouts,bindings:chan.streams(bindings),objectId:object,partId:part,faces:data.triangles.map(fn(q)=>q.face)};
    let result=scene.create(input)?;
    return Ok(Model{cornerTints:data.cornerTints,layout:a,mesh:result,vertices:data.vertices,triangles:data.triangles});
}
pub fn sourceDocument(a:Model)->t.Mesh {return a.layout.mesh;}
pub fn sourceVertex(a:Model,i:u32)->Option<String> {
    return if i<length(a.vertices) {Some(a.vertices.at_or(i,""))} else {None};
}
fn blank()->u.Triangle {return u.Triangle{face:"",corners:[]};}
pub fn triangleSource(a:Model,i:u32)->Option<u.Triangle> {
    return if i<length(a.triangles) {Some(a.triangles.at_or(i,blank()))} else {None};
}
record Slot {kind:String,asset:String,object:String,part:Option<String>,primitive:u32,}
record Frame {width:u32,height:u32,sources:List<Slot>,surface:List<u32>,triangle:List<u32>,weights:List<r.Point>,}
fn valid(f:Frame,weights:Bool)->Bool {
    let n=f64_from_u32(f.width)*f64_from_u32(f.height);
    return n==f64_from_u32(length(f.surface))&&length(f.triangle)==length(f.surface)&&(!weights||length(f.weights)==length(f.surface));
}
fn resolve(a:Model,slot:Slot,tri:u32)->Option<u32> {
    let m=a.mesh;
    if slot.kind!="mesh"||slot.asset!=m.id||slot.object!=m.objectId||slot.part!=m.partId||rem_or(slot.primitive,3,0)!=0 {return None;}
    let draw=k.drawIndex(f64_from_u32(slot.primitive),f64_from_u32(tri));
    if draw>=f64_from_u32(m.triangles) {return None;}
    return scene.sourceTriangle(m,g.unsigned(draw));
}
fn lookup(a:Model,f:Frame,i:u32)->Option<u32> {
    let none=Slot{kind:"",asset:"",object:"",part:None,primitive:0};
    return resolve(a,f.sources.at_or(f.surface.at_or(i,length(f.sources)),none),f.triangle.at_or(i,0));
}
record MapFaces {faces:List<String>,faceAt:List<i32>,}
pub fn modelFaces(a:Model,f:Frame)->Result<MapFaces,String> {
    if !valid(f,false) {return Err("Expected mesh source passes");}
    var faces:List<String>=[];
    var values:Buffer<i32>=Buffer.empty();
    for i in p.indices(length(f.surface)) {
        let name=lookup(a,f,i).fold(fn(j)=>a.triangles.at_or(j,blank()).face,fn(n)=>"");
        if name=="" {values=values.push(-1);}
        else {
            let slot=t.slot(faces,name);
            if slot==length(faces) {faces=faces.concat([name]);}
            values=values.push(i32_from_f64(f64_from_u32(slot)).fold(fn(x)=>x,fn(n)=> -1));
        }
    }
    return Ok(MapFaces{faces:faces,faceAt:values.freeze()});
}
fn position(a:u.Layout,id:String)->r.Point {
    let c=a.corners.at_or(t.slot(a.corners.map(fn(q)=>q.id),id),s.fallback());
    return t.point(a.mesh.vertices,c.vertex);
}
fn closer(a:u.Candidate,b:u.Candidate)->u.Candidate {
    return if b.distance<a.distance||(b.distance==a.distance&&t.before(b.id,a.id)) {b} else {a};
}
fn edgeCandidate(a:u.Layout,side:u.Side,point:r.Point)->u.Candidate {
    let x=position(a,side.corners.at_or(0,""));
    let y=position(a,side.corners.at_or(1,""));
    return u.Candidate{id:side.edge,face:side.face,distance:k.segmentDistance(point,x,y)};
}
fn nearest(a:u.Layout,face:String,point:r.Point,edges:Bool)->String {
    var best:u.Candidate=u.Candidate{id:"",face:"",distance:1e100f64};
    if edges {
        for edge in a.edges {
            for side in edge.sides {
                if side.face==face {best=closer(best,edgeCandidate(a,side,point));}
            }
        }
    } else {
        for c in a.corners {
            if c.face==face {
                let d=g.dist(point,t.point(a.mesh.vertices,c.vertex));
                best=closer(best,u.Candidate{id:c.id,face:c.face,distance:d});
            }
        }
    }
    return best.id;
}
record Pick {selection:u.Selection,triangle:Option<u32>,weights:Option<r.Point>,uv:Option<k.UV>,}
fn blend(uv:List<k.UV>,w:r.Point)->k.UV {
    let a=k.uvAt(uv,0);
    let b=k.uvAt(uv,1);
    let c=k.uvAt(uv,2);
    return s.xy(k.blend(a.x,b.x,c.x,w),k.blend(a.y,b.y,c.y,w));
}
fn resolveId(a:u.Layout,row:s.Row,domain:String,w:r.Point)->String {
    if domain=="faces" {return row.face;}
    if domain=="islands" {return u.faceIsland(a,row.face);}
    let ps=row.positions;
    let first=r.scale(ps.at_or(0,r.zero()),w.x);
    let point=g.mad(g.mad(first,ps.at_or(1,r.zero()),w.y),ps.at_or(2,r.zero()),w.z);
    return nearest(a,row.face,point,domain=="edges");
}
fn hit(a:Model,tri:u32,w:r.Point,pixel:k.UV,domain:String)->Result<Pick,String> {
    let layout=a.layout;
    let row=s.row(layout,layout.corners.map(fn(c)=>c.id),[],a.triangles.at_or(tri,blank()));
    let id=resolveId(layout,row,domain,w);
    let cut=domain=="edges"&&u.split(layout,id);
    let info=u.Hit{space:"model",status:"hit",point:pixel,sheet:None,candidates:[id],faces:[row.face],sides:[]};
    let limits:Option<List<u.Restriction>>=if cut {Some([u.Restriction{edge:id,face:row.face}])} else {None};
    let selected=u.deriveSelection(layout,domain,[id],limits,Some(info))?;
    return Ok(Pick{selection:selected,triangle:Some(tri),weights:Some(w),uv:Some(blend(row.uv,w))});
}
fn miss(a:u.Layout,domain:String,pixel:k.UV)->Result<Pick,String> {
    let info=u.Hit{space:"model",status:"miss",point:pixel,sheet:None,candidates:[],faces:[],sides:[]};
    let selected=u.deriveSelection(a,domain,[],None,Some(info))?;
    return Ok(Pick{selection:selected,triangle:None,weights:None,uv:None});
}
pub fn pickModel(a:Model,f:Frame,x:u32,y:u32,domain:String)->Result<Pick,String> {
    if x>=f.width||y>=f.height||!valid(f,true)||u.mode(domain)>3 {return Err("Expected in-bounds native model pixel and UV domain");}
    let i=y*f.width+x;
    let pixel=s.xy(f64_from_u32(x),f64_from_u32(y));
    return lookup(a,f,i).fold(fn(tri)=>hit(a,tri,f.weights.at_or(i,r.zero()),pixel,domain),fn(n)=>miss(a.layout,domain,pixel));
}
pub fn pickChannel(doc:chan.Document,a:Model,f:Frame,x:u32,y:u32,domain:String,set:u32)->Result<Pick,String> {
    if a.layout.revision!=doc.revision {return Err("Mesh and UV channels are from different revisions");}
    let selected=chan.inspect(doc,set)?;
    return pickModel(Model{..a,layout:selected},f,x,y,domain);
}
