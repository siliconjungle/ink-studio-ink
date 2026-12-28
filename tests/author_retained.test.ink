module Studio.AuthorRetained;
import "std:json" as j;
import "../src/portauthor_mesh_session.ink" as history;
import "../src/portauthor_mesh_revision.ink" as rev;
import "../src/portauthor_topology.ink" as t;
import "../src/portauthor_document.ink" as d;
import "../src/rig.ink" as r;
import "../src/portmesh_core.ink" as k;

// Run after the original Node probe in author_topology.test.ink.
// const mixed=T.create({...doc,id:'floor 🌿',vertices:[...doc.vertices,{id:'solo',position:[2,4,0]}],faces:[doc.faces[0],{...doc.faces[1],material:'clay',corners:doc.faces[1].corners.slice(0,3)}],edges:[{id:'rim',vertices:['v1','v0'],smooth:false,crease:0.25,uvSeam:true}]});
// const first=T.select(mixed,{domain:'faces',ids:['f0']});
// const merge=T.select(mixed,{from:first,ids:['f1'],operation:'add',convert:'vertices'});
// const patch={edges:[{id:'rim',smooth:null,crease:null,uvSeam:false}]};
// const revised=T.edit(mixed,patch);
// console.log(T.inspect(mixed).edges[0],first,merge,revised.edges[0],T.revision(revised));
// for(const f of [()=>T.select(revised,{from:first}),()=>T.edit(mixed,{edges:[{id:'rim',crease:1.1}]}),()=>T.edit(mixed,{removeFaces:['missing']})])try{f()}catch(e){console.log(e.message)}
fn vertex(id:String,x:f64,y:f64)->t.Vertex {return t.Vertex{id:id,position:r.point(x,y,0f64)};}
fn c(id:String,v:String,x:f64,y:f64)->t.Corner {return t.Corner{id:id,vertex:v,uv:k.UV{x:x,y:y},pinned:false};}
fn faces()->List<t.Face> {
    let a=t.Face{id:"f0",material:"default",corners:[c("c0","v0",0f64,0f64),c("c1","v1",0.5f64,0f64),c("c2","v4",0.5f64,1f64),c("c3","v3",0f64,1f64)]};
    let b=t.Face{id:"f1",material:"clay",corners:[c("c4","v1",0.5f64,0f64),c("c5","v2",1f64,0f64),c("c6","v5",1f64,1f64)]};
    return [a,b];
}
fn vertices()->List<t.Vertex> {
    return [vertex("v0",0f64,0f64),vertex("v1",1f64,0f64),vertex("v2",2f64,0f64),vertex("v3",0f64,1f64),
        vertex("v4",1f64,1f64),vertex("v5",2f64,1f64),vertex("solo",2f64,4f64)];
}
fn rim()->j.Json {
    return j.object([d.member("id",j.text("rim")),d.member("vertices",j.array([j.text("v1"),j.text("v0")])),
        d.member("smooth",j.boolean(false)),d.member("crease",j.number("0.25")),d.member("uvSeam",j.boolean(true))]);
}
fn mixed()->Result<t.Mesh,String> {return t.createWithEdges("floor 🌿",vertices(),faces(),[rim()]);}
fn clear()->j.Json {
    return j.object([d.member("id",j.text("rim")),d.member("smooth",j.null()),d.member("crease",j.null()),d.member("uvSeam",j.boolean(false))]);
}
fn test_revision()->Bool {
    return mixed().fold(fn(m)=>rev.revision(m)=="tm-d4kiyc-1sgczc8",fn(e)=>false);
}
fn edgeRoundtrip(m:t.Mesh)->Result<Bool,String> {
    let revised=t.editWithEdges(m,t.patch(),[clear()])?;
    let loaded=history.restore(history.snapshot(revised))?;
    let original=t.inspect(m);
    let first=original.edges.take(1);
    return Ok(rev.revision(revised)=="sf-f1pmne-bx14ge" && loaded==revised &&
        first.map(fn(e)=>e.vertices)==[["v0","v1"]] && first.map(fn(e)=>e.id)==["rim"] &&
        first.map(fn(e)=>e.crease)==[Some(0.25f64)] && first.map(fn(e)=>e.smooth)==[Some(false)] &&
        t.edgeIds(loaded.edges).at_or(0,"")=="rim" && original.triangles==3);
}
fn test_retained_edge()->Bool {return mixed().fold(fn(m)=>edgeRoundtrip(m).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);}
fn choices(m:t.Mesh)->Result<Bool,String> {
    let first=history.select(m,t.Query{..t.query("faces"),ids:Some(["f0"])},None,"")?;
    let merge=history.select(m,t.Query{..t.query(""),ids:Some(["f1"]),convert:"vertices"},Some(first),"add")?;
    let revised=t.editWithEdges(m,t.patch(),[clear()])?;
    return Ok(d.text(first,"revision")=="tm-d4kiyc-1sgczc8" && d.text(merge,"domain")=="vertices" &&
        d.get(merge,"ids")==j.array(["v0","v1","v2","v3","v4","v5"].map(fn(id)=>j.text(id))) &&
        history.select(revised,t.query(""),Some(first),"")==Err("Use a saved selection for the same topology revision and domain"));
}
fn test_saved_selection()->Bool {return mixed().fold(fn(m)=>choices(m).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);}
// console.log(T.select(mixed,{domain:'faces',filter:{facing:{direction:'+z'},materials:['clay']}}));
// console.log(T.select(mixed,{from:first,operation:'invert'}));
// console.log(T.select(mixed,{domain:'edges',filter:{crease:{min:0,max:1}}}));
// const x=T.edit(mixed,{edges:[{id:'rim',uvSeams:{2:true,1:true,3:false}}]});
// console.log(x.edges[0],T.revision(x));
fn pair(key:String,v:j.Json)->j.Json {return j.object([d.member("id",j.text("rim")),d.member(key,v)]);}
fn test_malformed()->Bool {
    return t.createWithEdges("mixed",vertices(),faces(),[rim(),rim()])==Err("Edges need unique nonempty IDs") &&
        t.createWithEdges("mixed",vertices(),faces(),[pair("vertices",j.array([j.text("v1"),j.text("solo")]))])==
            Err("Edge rim is not a polygon boundary");
}
fn failures(m:t.Mesh)->Bool {
    return t.editWithEdges(m,t.patch(),[pair("crease",j.number("1.1"))])==Err("Edge smooth and UV seam need booleans and crease needs a weight in [0, 1]") &&
        t.editWithEdges(m,t.patch(),[pair("uvSeams",j.object([d.member("32",j.boolean(false))]))])==
            Err("UV seam and pin flags need booleans on alternate layout numbers") &&
        t.edit(m,t.Patch{..t.patch(),removeFaces:["missing"]})==Err("Unknown or conflicting faces ID missing");
}
fn test_edit_failures()->Bool {return mixed().fold(fn(m)=>failures(m),fn(e)=>false);}
fn flags()->j.Json {
    return pair("uvSeams",j.object([d.member("2",j.boolean(true)),d.member("1",j.boolean(true)),d.member("3",j.boolean(false))]));
}
fn inspected(m:t.Mesh)->Result<Bool,String> {
    let next=t.editWithEdges(m,t.patch(),[flags()])?;
    let row=history.inspect(next);
    let use=j.object([d.member("face",j.text("f0")),d.member("from",j.text("c0")),d.member("to",j.text("c1"))]);
    let expected=j.object([d.member("id",j.text("rim")),d.member("smooth",j.boolean(false)),d.member("crease",j.number("0.25")),
        d.member("uvSeam",j.boolean(true)),d.member("uvSeams",j.object([d.member("1",j.boolean(true)),d.member("2",j.boolean(true))])),
        d.member("vertices",j.array([j.text("v0"),j.text("v1")])),d.member("uses",j.array([use]))]);
    return Ok(d.get(row,"vertices")==j.number("7") && d.get(row,"faces")==j.number("2") && d.get(row,"triangles")==j.number("3") &&
        j.elements(d.get(row,"edges")).fold(fn(es)=>es.at_or(0,j.null())==expected,fn(e)=>false) &&
        rev.revision(next)=="ug-1p5w6wj-1uzg8i7" && history.restore(history.snapshot(next))==Ok(next));
}
fn test_inspect()->Bool {return mixed().fold(fn(m)=>inspected(m).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);}
fn filtered(m:t.Mesh)->Result<Bool,String> {
    let facing=t.select(m,t.Query{..t.query("faces"),facing:"+z",materials:["clay"]})?;
    let creases=t.select(m,t.Query{..t.query("edges"),crease:true,hi:1f64})?;
    let first=history.select(m,t.Query{..t.query("faces"),ids:Some(["f0"])},None,"")?;
    let inverse=history.select(m,t.query(""),Some(first),"invert")?;
    return Ok(facing.ids==["f1"] && length(creases.ids)==0 && d.get(inverse,"ids")==j.array([j.text("f1")]));
}
fn test_filters()->Bool {return mixed().fold(fn(m)=>filtered(m).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);}
fn reopen(m:t.Mesh)->Result<Bool,String> {
    let original=history.save(d.empty(3),"floor",None,m,t.Pick{domain:"faces",ids:["f0"]})?;
    let updated=history.apply(original,"floor",t.patch(),[clear()],t.query(""),"invert")?;
    let saved=d.get(d.get(updated.current,"topologySelections"),"floor");
    let copy=d.restoreSession(d.empty(3),d.exportSession(updated));
    let state=history.open(copy,"floor")?;
    return Ok(d.text(saved,"format")=="ink-studio/mesh-selection" && d.text(saved,"revision")=="sf-f1pmne-bx14ge" &&
        state.pick.ids==["f1"] && d.undo(copy).current==original.current && d.redo(d.undo(copy)).current==updated.current);
}
fn test_reopen()->Bool {return mixed().fold(fn(m)=>reopen(m).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);}
// for(const f of [()=>T.create({...mixed,edges:[mixed.edges[0],mixed.edges[0]]}),()=>T.create({...mixed,edges:[{id:'rim',vertices:['v1','solo']}]}),()=>T.edit(mixed,{edges:[{id:'rim',uvSeams:{32:false}}]})])try{f()}catch(e){console.log(e.message)}
// console.log(T.select(mixed,{domain:'vertices',ids:['solo'],traverse:'island'}));
fn test_isolated_vertex()->Bool {
    let q=t.Query{..t.query("vertices"),ids:Some(["solo"]),traverse:"island"};
    return mixed().fold(fn(m)=>t.select(m,q)==Ok(t.Pick{domain:"vertices",ids:["solo"]}),fn(e)=>false);
}
