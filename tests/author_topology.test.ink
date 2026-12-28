module Studio.AuthorTopology;
import "../src/portauthor_mesh_session.ink" as history;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_repair.ink" as op;
import "../src/portauthor_topology.ink" as t;
import "../src/rig.ink" as r;
import "../src/portmesh_core.ink" as k;

// Node probe from Studio at the pinned source revision.
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const src=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/'+n+'.js'],{encoding:'utf8'});
// const T=Function('const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),src('material-uv'),src('mesh-uv'),...['p00-procedural','p01-procedural-surfaces','p02-procedural-mesh','p04-profile-triangulation','p04a-mesh-topology','p04d-topology-selection','p04f-mesh-health','p04fa-mesh-winding','p04g-mesh-repair','p04h-mesh-cut-geometry','p04i-mesh-cut-caps','p04k-face-region-geometry','p04l-face-region-clearance','p04la-extrusion-uv','p04m-mesh-face-region','p04n-mesh-edge-flow-data','p04v-mesh-shading','p23-authoring-document','p23-mesh-topology-scene','p04zj-mesh-uv-edit'].map(read)].join('\n')+'\nreturn KIT.meshTopology')();
// const points=[[0,0,0],[1,0,0],[2,0,0],[0,1,0],[1,1,0],[2,1,0]];
// const doc=T.create({id:'tile',vertices:points.map((position,i)=>({id:'v'+i,position})),faces:[[0,1,4,3],[1,2,5,4]].map((ids,i)=>({id:'f'+i,corners:ids.map((v,k)=>({id:'c'+(4*i+k),vertex:'v'+v,uv:[points[v][0]/2,points[v][1]]}))}))});
// const revision=T.revision(doc),selection=T.select(doc,{domain:'faces',ids:['f0']});
// console.log(selection,T.select(doc,{domain:'edges',ids:[doc.edges[1].id],traverse:'ring'}));
// const plan=T.planFaceRegion(doc,{revision,id:'up',selection,operation:{kind:'extrude',distance:2}});
// console.log(JSON.stringify(plan.patch).slice(0,950))
// const edge=doc.edges[1].id;
// const sewn=T.edit(doc,{edges:[{id:edge,uvSeam:true}]});
// console.log(T.select(sewn,{domain:'edges',filter:{seam:true}}),T.select(doc,{domain:'edges',ids:[doc.edges[0].id],traverse:'loop'}));
// const flip=T.planRepair(doc,{revision,operations:[{kind:'winding',faces:['f1']}]});
// console.log(flip.document.faces[1].corners.map(c=>c.id));
// const op={kind:'weld',keep:'v0',remove:['v1'],maxDistance:1};
// try{T.planRepair(doc,{revision,operations:[op]})}catch(e){console.log(e.message)}
// const split=T.edit(doc,{vertices:[{id:'split',position:[1,0,0]}],faces:[{...doc.faces[1],corners:doc.faces[1].corners.map(c=>c.vertex==='v1'?{...c,vertex:'split'}:c)}]});
// const fixed=T.planRepair(split,{revision:T.revision(split),operations:[{...op,keep:'v1',remove:['split'],maxDistance:0}]});
// console.log(fixed.report.canCommit,JSON.stringify(fixed.document)===JSON.stringify(doc));
// const cut=id=>({op:'cut',ids:[id]});
// const pin={op:'pin',pinned:true,ids:['c1','c4']};
// const result=T.uv.plan(doc,{revision,operations:[cut(doc.edges[1].id),pin]});
// console.log(result.document.edges[1], result.document.faces[0].corners[1],result.document.faces[1].corners[0]);
// for(const op of [cut(doc.edges[0].id),cut('unknown')])try{T.uv.plan(doc,{operations:[op]})}catch(e){console.log(e.message)}
// console.log(T.inspect(doc).edges[1],T.select(doc,{domain:'faces',traverse:'boundary'}));
fn corner(id:String,v:String,x:f64,y:f64)->t.Corner {return t.Corner{id:id,vertex:v,uv:k.UV{x:x,y:y},pinned:false};}
fn vertex(id:String,x:f64,y:f64)->t.Vertex {return t.Vertex{id:id,position:r.point(x,y,0f64)};}
fn tile()->Result<t.Mesh,String> {
    let vs=[vertex("v0",0f64,0f64),vertex("v1",1f64,0f64),vertex("v2",2f64,0f64),vertex("v3",0f64,1f64),vertex("v4",1f64,1f64),vertex("v5",2f64,1f64)];
    let left=t.Face{id:"f0",material:"default",corners:[corner("c0","v0",0f64,0f64),corner("c1","v1",0.5f64,0f64),
        corner("c2","v4",0.5f64,1f64),corner("c3","v3",0f64,1f64)]};
    let right=t.Face{id:"f1",material:"default",corners:[corner("c4","v1",0.5f64,0f64),corner("c5","v2",1f64,0f64),
        corner("c6","v5",1f64,1f64),corner("c7","v4",0.5f64,1f64)]};
    return t.create("tile",vs,[left,right]);
}
fn test_incidence()->Bool {
    return tile().fold(fn(m)=>inspect(m),fn(e)=>false);
}
fn inspect(m:t.Mesh)->Bool {
    let report=t.inspect(m);
    let shared=report.edges.filter(fn(e)=>length(e.uses)==2);
    return report.vertices==6 && report.triangles==4 && report.faces==2 && length(report.edges)==7 &&
        shared.map(fn(e)=>e.id)==["edge/[\"v1\",\"v4\"]"] && shared.map(fn(e)=>e.uses)==[[t.Link{face:"f0",from:"c1",to:"c2"},t.Link{face:"f1",from:"c7",to:"c4"}]];
}
fn pick(m:t.Mesh,q:t.Query)->List<String> {return t.select(m,q).fold(fn(p)=>p.ids,fn(e)=>[e]);}
fn selection(m:t.Mesh)->Bool {
    let q=t.query("edges");
    let ring=t.Query{..q,ids:Some([t.edgeId("v1","v4")]),traverse:"ring"};
    let loop=t.Query{..q,ids:Some([t.edgeId("v0","v1")]),traverse:"loop"};
    let both=t.Query{..t.query("faces"),traverse:"boundary"};
    let outer=[t.edgeId("v0","v1"),t.edgeId("v0","v3"),t.edgeId("v1","v2"),t.edgeId("v2","v5"),t.edgeId("v3","v4"),t.edgeId("v4","v5")];
    return pick(m,ring)==[t.edgeId("v0","v3"),t.edgeId("v1","v4"),t.edgeId("v2","v5")] && pick(m,loop)==outer &&
        pick(m,both)==outer && pick(m,t.Query{..ring,convert:"faces"})==["f0","f1"];
}
fn test_selection()->Bool {return tile().fold(fn(m)=>selection(m),fn(e)=>false);}
fn seam(m:t.Mesh)->Result<Bool,String> {
    let id=t.edgeId("v1","v4");
    let q=t.Query{..t.query("edges"),seam:Some(true)};
    let next=t.edit(m,t.Patch{..t.patch(),seams:[t.Seam{id:id,enabled:true}]})?;
    return Ok(pick(m,q)==[] && pick(next,q)==[id] && next.faces==m.faces);
}
fn test_seam()->Bool {return tile().fold(fn(m)=>seam(m).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);}
fn flip(m:t.Mesh)->Result<Bool,String> {
    let reversed=op.winding(m,["f1"])?;
    let restored=op.orient(reversed,"f0")?;
    return Ok(restored==m && reversed.faces.map(fn(f)=>f.corners.map(fn(c)=>c.id))==[["c0","c1","c2","c3"],["c4","c7","c6","c5"]]);
}
fn test_winding()->Bool {return tile().fold(fn(m)=>flip(m).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);}
fn split(m:t.Mesh)->Result<t.Mesh,String> {
    let f=m.faces.at_or(1,t.Face{id:"",material:"",corners:[]});
    let cs=f.corners.map(fn(c)=>if c.vertex=="v1" {t.Corner{..c,vertex:"split"}} else {c});
    return t.edit(m,t.Patch{..t.patch(),vertices:[vertex("split",1f64,0f64)],faces:[t.Face{..f,corners:cs}]});
}
fn weld(m:t.Mesh)->Result<Bool,String> {
    let bad=op.Weld{keep:"v0",remove:["v1"],maxDistance:1f64,removeCollapsed:false};
    let separated=split(m)?;
    let joined=op.weld(separated,op.Weld{keep:"v1",remove:["split"],maxDistance:0f64,removeCollapsed:false})?;
    return Ok(joined==m && length(separated.edges)==8 && op.weld(m,bad)==Err("Weld would collapse different corner UVs on f0") &&
        op.weld(m,op.Weld{..bad,maxDistance:0.99f64})==Err("Weld vertices exceed the maximum distance"));
}
fn test_weld()->Bool {return tile().fold(fn(m)=>weld(m).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);}
fn up(m:t.Mesh)->Result<t.Mesh,String> {return op.extrude(m,"up",t.Pick{domain:"faces",ids:["f0"]},2f64,true);}
fn cap(m:t.Mesh)->Bool {
    let first=m.faces.at_or(0,t.Face{id:"",material:"",corners:[]});
    let wall=m.faces.at_or(2,t.Face{id:"",material:"",corners:[]});
    return length(m.vertices)==10 && length(m.faces)==6 && t.inspect(m).triangles==12 &&
        t.point(m.vertices,"region/up/vertex/3")==r.point(1f64,1f64,2f64) &&
        t.at(first,2)==corner("c2","region/up/vertex/3",0.5f64,1f64) &&
        wall.id=="region/up/rim/5" && t.at(wall,2)==corner("region/up/corner/8","region/up/vertex/2",0.25f64,1f64);
}
fn test_extrude()->Bool {return tile().fold(fn(m)=>up(m).fold(fn(v)=>cap(v),fn(e)=>false),fn(e)=>false);}
fn cutAndPin(m:t.Mesh)->Result<t.Mesh,String> {
    let cut=t.cut(m,[t.edgeId("v1","v4")])?;
    return t.pin(cut,["c1","c4"],true);
}
fn checkUV(m:t.Mesh)->Result<Bool,String> {
    let next=cutAndPin(m)?;
    let marked=next.faces.map(fn(f)=>f.corners.filter(fn(c)=>c.pinned).map(fn(c)=>c.id));
    let cleared=t.pin(next,["c1","c4"],false)?;
    return Ok(marked==[["c1"],["c4"]] && cleared.faces==m.faces && t.edgeIds(next.edges.filter(fn(e)=>e.seam))==[t.edgeId("v1","v4")] &&
        t.cut(m,[t.edgeId("v0","v1")])==Err("Cut and stitch need two-sided manifold edges on one material sheet") &&
        t.cut(m,["unknown"])==Err("Choose existing UV edges by their stable IDs"));
}
fn test_uv()->Bool {return tile().fold(fn(m)=>checkUV(m).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);}
fn reopen(s:d.Editor,before:history.State,after:history.State)->Result<Bool,String> {
    let copy=d.restoreSession(d.empty(4),d.exportSession(s));
    let loaded=history.open(copy,"floor")?;
    let back=d.undo(copy);
    let original=history.open(back,"floor")?;
    let restored=history.open(d.redo(back),"floor")?;
    return Ok(copy.error=="" && copy.revision==2f64 && loaded==after && restored==after && original==before &&
        history.save(copy,"floor",Some(before.mesh),after.mesh,after.pick)==Err("Stale topology edit"));
}
fn session(m:t.Mesh)->Result<Bool,String> {
    let before=history.State{mesh:m,pick:t.Pick{domain:"faces",ids:["f0"]}};
    let s=history.save(d.empty(4),"floor",None,m,before.pick)?;
    let next=cutAndPin(m)?;
    let after=history.State{mesh:next,pick:t.Pick{domain:"edges",ids:[t.edgeId("v1","v4")]}};
    let changed=history.save(s,"floor",Some(m),next,after.pick)?;
    return reopen(changed,before,after);
}
fn test_history()->Bool {return tile().fold(fn(m)=>session(m).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);}
fn grouped(m:t.Mesh)->Result<Bool,String> {
    let before=history.State{mesh:m,pick:t.Pick{domain:"faces",ids:["f0"]}};
    let first=history.save(d.empty(4),"floor",None,m,before.pick)?;
    let raised=up(m)?;
    let draft=history.save(d.begin(first,"Raise face and pin"),"floor",Some(m),raised,before.pick)?;
    let pinned=t.pin(raised,["c0"],true)?;
    let after=history.State{mesh:pinned,pick:t.Pick{domain:"faces",ids:["region/up/rim/5"]}};
    let second=history.save(draft,"floor",Some(raised),pinned,after.pick)?;
    return reopen(d.commit(second),before,after);
}
fn test_transaction()->Bool {return tile().fold(fn(m)=>grouped(m).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);}
