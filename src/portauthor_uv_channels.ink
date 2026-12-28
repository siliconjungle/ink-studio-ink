module Studio.AuthorUVChannels;
import "portauthor_uv.ink" as u;
import "portauthor_uv_edit.ink" as edit;
import "portauthor_uv_pack.ink" as pack;
import "portauthor_topology.ink" as t;
import "portauthor_mesh_revision.ink" as rev;
import "scene_meshes.ink" as scene;
import "geometry_interchange.ink" as io;
import "portmesh_core.ink" as k;
import "scene_revisions.ink" as enc;
import "geometry_profile.ink" as p;

// Each imported set shares the physical topology and stable corner order.
// A retained pick is scoped to its layout and to the whole document revision.
record Binding {channel:String,set:u32,}
record Alternate {set:u32,values:List<k.UV>,cuts:List<List<u32>>,}
record Sheet {set:u32,layout:u.Layout,}
record Document {base:u.Layout,sheets:List<Sheet>,bindings:List<Binding>,tints:List<List<f64>>,revision:String,}
fn validChannel(name:String)->Bool {return io.binding(name,scene.mask(name));}
fn streams(rows:List<Binding>)->List<io.Binding> {
    return rows.map(fn(q)=>io.Binding{name:q.channel,layout:q.set});
}
pub fn resolve(doc:Document,name:String)->Result<u32,String> {
    if !validChannel(name) {return Err("Unknown material channel");}
    return Ok(scene.resolve(streams(doc.bindings),name));
}
pub fn inspect(doc:Document,set:u32)->Result<u.Layout,String> {
    if set==0 {return Ok(doc.base);}
    let selected=doc.sheets.filter(fn(q)=>q.set==set);
    if length(selected)==0 {return Err("Missing UV set on the retained model");}
    return Ok(selected.at_or(0,Sheet{set:0,layout:doc.base}).layout);
}
fn pair(q:k.UV)->String {return enc.array([rev.number(q.x),rev.number(q.y)]);}
fn comma(values:List<String>)->String {
    var text:String="";
    for v in values {text=enc.cat([text,if text=="" {""} else {","},v]);}
    return text;
}
fn attrs(doc:Document,i:u32)->String {
    let color=doc.tints.at_or(i,[]);
    var entries:List<String>=[];
    if length(color)>0 {entries=[string_concat("\"tint\":",enc.array(color.map(fn(q)=>rev.number(q))))];}
    let names=doc.sheets.map(fn(q)=>u.name("uv/",q.set));
    for name in t.ordered(names) {
        let layer=doc.sheets.at_or(t.slot(names,name),Sheet{set:0,layout:doc.base});
        let coord=layer.layout.corners.map(fn(c)=>c.uv);
        entries=entries.concat([enc.cat([rev.quote(name),":",pair(k.uvAt(coord,i))])]);
    }
    return if length(entries)==0 {""} else {enc.cat([",\"attributes\":{",comma(entries),"}"])};
}
fn corner(doc:Document,c:t.Corner)->String {
    let i=t.slot(doc.base.corners.map(fn(q)=>q.id),c.id);
    let pins=doc.sheets.filter(fn(q)=>q.layout.corners.map(fn(v)=>v.pinned).at_or(i,false)).map(fn(q)=>q.set);
    let flags=pins.map(fn(n)=>string_concat(rev.quote(u.name("",n)),":true"));
    return enc.cat(["{\"id\":",rev.quote(c.id),",\"vertex\":",rev.quote(c.vertex),",\"uv\":",pair(c.uv),attrs(doc,i),
        if c.pinned {",\"uvPinned\":true"} else {""},if length(flags)>0 {enc.cat([",\"uvPins\":{",comma(flags),"}"])} else {""},"}"]);
}
fn face(doc:Document,f:t.Face)->String {
    return enc.cat(["{\"id\":",rev.quote(f.id),",\"material\":",rev.quote(f.material),",\"corners\":",
        enc.array(f.corners.map(fn(c)=>corner(doc,c))),"}"]);
}
fn edge(doc:Document,e:t.Edge)->String {
    let cuts=doc.sheets.filter(fn(q)=>length(q.layout.edges.filter(fn(v)=>v.id==e.id&&v.authored))>0);
    return rev.edge(t.Edge{..e,uvSeams:cuts.map(fn(q)=>q.set)});
}
fn digest(doc:Document)->String {
    let m=doc.base.mesh;
    let bindings=doc.bindings.map(fn(q)=>enc.cat([rev.quote(q.channel),":",u.name("",q.set)]));
    let suffix=if length(bindings)==0 {""} else {enc.cat([",\"uvBindings\":{",comma(bindings),"}"])};
    let start=rev.Digest{count:0,value:k.Revision{first:2166136261,second:2654435769}};
    var h:rev.Digest=rev.add(start,enc.cat(["{\"format\":\"ink-studio/mesh-topology\",\"version\":1,\"id\":",rev.quote(m.id),
        ",\"vertices\":",enc.array(m.vertices.map(fn(v)=>rev.vertex(v))),",\"edges\":",enc.array(m.edges.map(fn(e)=>edge(doc,e))),",\"faces\":["]));
    var sep:String="";
    for f in m.faces {h=rev.add(h,string_concat(sep,face(doc,f)));sep=",";}
    let end=rev.add(h,enc.cat(["]",suffix,"}"]));
    return enc.cat([enc.base36(end.count),"-",enc.base36(end.value.first),"-",enc.base36(end.value.second)]);
}
fn marked(layout:u.Layout,key:String,set:u32,bindings:List<io.Binding>)->u.Layout {return u.Layout{..layout,revision:key,set:set,bindings:bindings};}
fn publish(doc:Document)->Document {
    let key=digest(doc);
    let bindings=streams(doc.bindings);
    let sheets=doc.sheets.map(fn(q)=>Sheet{..q,layout:marked(q.layout,key,q.set,bindings)});
    return Document{..doc,base:marked(doc.base,key,0,bindings),sheets:sheets,revision:key};
}
fn colors(rows:List<List<f64>>,count:u32)->Bool {
    if length(rows)==0 {return true;}
    if length(rows)!=count {return false;}
    var valid:Bool=true;
    var width:u32=0;
    for i in p.indices(count) {
        let c=rows.at_or(i,[]);
        if rem_or(i,3,0)==0 {width=length(c);}
        valid=valid&&(width==0||width==3||width==4)&&length(c)==width&&foldl(c,true,fn(v)=>fn(ok)=>ok&&v>=0f64&&v<=1f64);
    }
    return valid;
}
fn sheet(input:u.Import)->Result<u.Layout,String> {
    let doc=u.fromTriangles(input)?;
    return u.inspect(doc,[]);
}
fn layers(input:u.Import,sets:List<Alternate>)->Result<List<Sheet>,String> {
    var out:List<Sheet>=[];
    var error:String="";
    for i in p.indices(31) {
        for row in sets {
            if row.set==i+1&&error=="" {
                let next=sheet(u.Import{..input,uvs:row.values,cuts:row.cuts});
                error=next.fold(fn(q)=>"",fn(e)=>e);
                let current=out;
                out=next.fold(fn(q)=>current.concat([Sheet{set:row.set,layout:q}]),fn(e)=>current);
            }
        }
    }
    if error!="" {return Err(error);}
    if length(out)!=length(sets)||!t.unique(out.map(fn(q)=>u.name("",q.set))) {return Err("Use distinct alternate UV sets 1 to 31");}
    return Ok(out);
}
pub fn fromTriangles(input:u.Import,sets:List<Alternate>,bindings:List<Binding>,tints:List<List<f64>>)->Result<Document,String> {
    let names=bindings.map(fn(q)=>q.channel);
    if !t.unique(names)||!foldl(bindings,true,fn(q)=>fn(ok)=>ok&&validChannel(q.channel)&&q.set<=31) {return Err("Invalid UV bindings");}
    if !colors(tints,length(input.indices)) {return Err("Expected three matching RGB or RGBA tints per tinted face");}
    let base=sheet(input)?;
    let alternates=layers(input,sets)?;
    let ordered=t.ordered(names).map(fn(name)=>Binding{channel:name,set:io.find(streams(bindings),name,0)});
    return Ok(publish(Document{base:base,sheets:alternates,bindings:ordered,tints:tints,revision:""}));
}
fn materials(layout:u.Layout,names:List<String>)->Result<u.Layout,String> {
    if layout.mesh.faces.map(fn(f)=>f.material)==names {return Ok(layout);}
    let faces=layout.mesh.faces.map_indexed(fn(i)=>fn(f)=>t.Face{..f,material:names.at_or(i,f.material)});
    let mesh=t.edit(layout.mesh,t.Patch{..t.patch(),faces:faces})?;
    return u.inspect(mesh,[]);
}
fn replace(doc:Document,set:u32,layout:u.Layout)->Result<Document,String> {
    let names=layout.mesh.faces.map(fn(f)=>f.material);
    let base=(if set==0 {materials(layout,names)} else {materials(doc.base,names)})?;
    var out:List<Sheet>=[];
    var error:String="";
    for q in doc.sheets {
        let updated=materials(if q.set==set {layout} else {q.layout},names);
        let previous=error;
        error=updated.fold(fn(x)=>previous,fn(e)=>e);
        out=out.concat([Sheet{..q,layout:updated.fold(fn(x)=>x,fn(e)=>q.layout)}]);
    }
    if error!="" {return Err(error);}
    return Ok(publish(Document{..doc,base:base,sheets:out}));
}
pub fn apply(doc:Document,set:u32,revision:String,ops:List<edit.Operation>)->Result<Document,String> {
    let layout=inspect(doc,set)?;
    let plan=edit.plan(layout,revision,ops)?;
    if !plan.canCommit {return Err("UV plan conflicts with retained geometry");}
    return replace(doc,set,plan.layout);
}
pub fn prepare(doc:Document,set:u32,revision:String,o:pack.Options)->Result<Document,String> {
    let layout=inspect(doc,set)?;
    let result=pack.prepare(layout,revision,o)?;
    if !result.canCommit {return Err(result.error);}
    return replace(doc,set,result.layout);
}

record Tint {color:List<f64>,tolerance:f64,all:Bool,}
record Matched {face:String,corners:List<String>,}
record Tinted {selection:u.Selection,query:Tint,matches:List<Matched>,}
fn matches(color:List<f64>,q:Tint)->Bool {
    if length(color)==0 {return false;}
    let epsilon=q.tolerance+(if q.tolerance==0f64 {0f64} else {2.220446049250313e-16f64});
    var ok:Bool=true;
    for i in p.indices(length(q.color)) {
        let diff=color.at_or(i,1f64)-q.color.at_or(i,0f64);
        ok=ok&&diff>= -epsilon&&diff<=epsilon;
    }
    return ok;
}
pub fn selectTint(doc:Document,set:u32,q:Tint)->Result<Tinted,String> {
    if !(q.tolerance>=0f64&&q.tolerance<=1f64&&(length(q.color)==3||length(q.color)==4)&&
        foldl(q.color,true,fn(v)=>fn(ok)=>ok&&v>=0f64&&v<=1f64)) {return Err("Expected a normalized RGB or RGBA query");}
    let a=inspect(doc,set)?;
    let ids=a.corners.map(fn(c)=>c.id);
    var out:Buffer<Matched>=Buffer.empty();
    for face in a.keys.faces {
        let corners=a.corners.filter(fn(c)=>c.face==face);
        let hits=corners.filter(fn(c)=>matches(doc.tints.at_or(t.slot(ids,c.id),[]),q));
        if length(hits)>0&&(!q.all||length(hits)==length(corners)) {
            out=out.push(Matched{face:face,corners:t.ordered(hits.map(fn(c)=>c.id))});
        }
    }
    let found=out.freeze();
    let selection=u.select(a,"faces",found.map(fn(x)=>x.face))?;
    return Ok(Tinted{selection:selection,query:q,matches:found});
}
