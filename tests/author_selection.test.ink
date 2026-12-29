module Studio.AuthorSelection;
import "../src/portauthor_selection.ink" as s;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_groups.ink" as g;
import "std:json" as j;
import "../src/portauthor_transform.ink" as t;

// Reproduce with the pinned A from author_placement.test.ink.
// const d=A.document(),g=A.groups,p=A.constructionPlane,s=A.scenePrefabs;
// for(const id of ['hall','dock','lamp','flag'])d.create(id,{id,...id==='lamp'&&{parent:'hall',anchor:{host:'dock',surface:'floor',uv:[0,1]}},...id==='flag'&&{parent:'lamp'}});
// console.log(g.select(d,['hall','lamp','hall']),g.select(d,['dock','lamp']));
// g.remember(d,['dock','lamp','dock'],{id:'a',name:'   Gate  '});
// console.log(g.remove(d,['dock','lamp']),g.bookmarks(d),d.history());d.undo();console.log(g.bookmarks(d)); console.log(g.forget(d,'a'),g.forget(d,'a'),d.history());
// console.log(g.delta({pivot:[1,2,3]},{yaw:Math.PI/2,translate:[2,0,-1]}));
fn create(doc:d.Editor,id:String,fields:List<j.Member>)->d.Editor {
    return d.create(doc,id,[d.member("id",j.text(id))].concat(fields));
}
fn scene()->d.Editor {
    let dock=create(create(d.empty(100),"hall",[]),"dock",[]);
    let anchor=j.object([d.member("host",j.text("dock")),d.member("surface",j.text("floor")),d.member("uv",j.array([j.number("0"),j.number("1")]))]);
    let lamp=create(dock,"lamp",[d.member("parent",j.text("hall")),d.member("anchor",anchor)]);
    return create(lamp,"flag",[d.member("parent",j.text("lamp"))]);
}
fn test_attachment_roots()->Bool {
    let doc=scene();
    let hall=s.select(doc.current,["hall","lamp","hall"]);
    let dock=s.select(doc.current,["dock","lamp"]);
    return doc.error=="" && hall.members==["hall","lamp"] && hall.roots==hall.members && hall.closure==["hall","lamp","flag"] &&
        dock.members==["dock","lamp"] && dock.roots==["dock"] && dock.closure==["dock","lamp","flag"] &&
        s.select(doc.current,["missing"]).error=="Groups need existing entity IDs";
}
fn gate(active:List<String>)->s.Bookmark {
    return s.Bookmark{id:"a",name:"Gate",members:["dock","lamp"],active:active};
}
fn test_bookmarked_removal()->Bool {
    let doc=scene();
    let saved=s.remember(doc,["dock","lamp","dock"],"a",Some("   Gate  "));
    let erased=s.remove(saved,["dock","lamp"],None);
    let back=d.undo(erased.doc);
    let dropped=s.forget(back,"a");
    return saved.error=="" && erased.removed==["dock","lamp","flag"] && erased.doc.revision==6f64 &&
        erased.doc.past.map(fn(row)=>row.label)==["Create hall","Create dock","Create lamp","Create flag","Bookmark group","Remove group"] &&
        s.bookmarks(erased.doc.current)==[gate([])] && s.bookmarks(back.current)==[gate(["dock","lamp"])] &&
        back.current==saved.current && d.redo(back).current==erased.doc.current &&
        s.bookmarks(dropped.current)==[] && dropped.past.map(fn(row)=>row.label).drop(5)==["Remove group bookmark"] &&
        s.forget(dropped,"a")==dropped && d.redo(dropped)==dropped;
}
fn test_nested_group_history()->Bool {
    let doc=scene();
    let saved=s.remember(d.begin(doc,"Arrange"),["dock"],"first",None);
    let next=s.remember(saved,["hall"],"second",None);
    let edited=s.remember(next,["lamp"],"first",Some(" 🌲 North　"));
    let deleted=s.remove(edited,["flag"],None);
    let final=d.commit(deleted.doc);
    let rows=s.bookmarks(final.current);
    return rows.map(fn(row)=>row.name)==["second","🌲 North"] && final.revision==5f64 &&
        final.past.map(fn(row)=>row.label).drop(4)==["Arrange"] && d.undo(final).current==doc.current &&
        s.remember(doc,["lamp"],"constructor",None).error=="A group bookmark needs an ID, name and selection";
}
fn test_pivot_delta()->Bool {
    let delta=g.delta([2f64,0f64,-1f64],1.5707963267948966f64,[1f64,2f64,3f64]);
    let invalid=g.delta([0f64,0f64,0f64],f64_from_bits(9218868437227405312),[0f64,0f64,0f64]);
    return length(invalid.R)==0 && delta.t==[0f64,0f64,3f64] && delta.R.at_or(2,0f64)==1f64 && delta.R.at_or(6,0f64)==-1f64 &&
        g.point(delta,[1f64,2f64,3f64])==[3f64,2f64,2f64];
}

// For this capture include p01-procedural-surfaces just after p00-procedural
// in the probe and return KIT from Function. A is KIT.authoring.
// const d=A.document(),g=A.groups;
// d.create('hall',{id:'hall',parameters:{transform:{position:[0,2,3],rotation:.25},paint:'red'}});
// d.create('dock',{id:'dock',parameters:{transform:{position:[2,2,3],rotation:[0,0,0],scale:[2,3,4]}}});
// d.create('pane',{id:'pane',parent:'hall'});
// const plan=g.capture(d,['pane','dock','hall'],{frame:e=>KIT.procedural.transforms.local(e.parameters.transform)});
// console.log(plan.pivot,plan.graph,g.apply(d,plan,{yaw:Math.PI/2,translate:[2,0,-1]}));
// console.log(JSON.stringify(d.entities().map(e=>e.parameters)),d.history());d.undo();console.log(d.get('hall').parameters);
fn positioned(id:String,params:j.Json,doc:d.Editor)->d.Editor {
    return create(doc,id,[d.member("parameters",params)]);
}
fn transformScene()->d.Editor {
    let hall=j.object([d.member("position",t.numericArray([0f64,2f64,3f64])),d.member("rotation",j.number("0.25"))]);
    let dock=j.object([d.member("position",t.numericArray([2f64,2f64,3f64])),d.member("rotation",t.numericArray([0f64,0f64,0f64])),d.member("scale",t.numericArray([2f64,3f64,4f64]))]);
    let first=positioned("hall",j.object([d.member("transform",hall),d.member("paint",j.text("red"))]),d.empty(100));
    let second=positioned("dock",j.object([d.member("transform",dock)]),first);
    return create(second,"pane",[d.member("parent",j.text("hall"))]);
}
fn params(doc:d.Editor,id:String)->j.Json {return d.get(d.get(d.get(doc.current,"entities"),id),"parameters");}
fn test_transform_roots()->Bool {
    let doc=transformScene();
    let plan=t.capture(doc.current,["pane","dock","hall"],None);
    let next=t.apply(doc,plan,[2f64,0f64,-1f64],1.5707963267948966f64,None);
    let hall=d.get(params(next,"hall"),"transform");
    let dock=d.get(params(next,"dock"),"transform");
    return plan.graph.roots==["dock","hall"] && plan.pivot==[1f64,2f64,3f64] && next.error=="" &&
        t.xyz(d.get(hall,"position"))==[3f64,2f64,3f64] && d.number(d.get(hall,"rotation"))==1.8207963267948966f64 &&
        d.text(params(next,"hall"),"paint")=="red" && t.xyz(d.get(dock,"position"))==[3f64,2f64,1.0000000000000002f64] &&
        t.xyz(d.get(dock,"rotation"))==[0f64,1.5707963267948966f64,0f64] && t.xyz(d.get(dock,"scale"))==[2f64,3f64,4f64] &&
        params(next,"pane")==j.object([]) && next.past.map(fn(row)=>row.label).drop(3)==["Transform group"] &&
        d.undo(next).current==doc.current;
}

// In the four-entity scene print g.copy(d,['lamp','dock']), then d.entities()
// and d.history(). Undo must restore the allocation counter to one.
fn test_copy_links()->Bool {
    let doc=scene();
    let result=s.copy(doc,["lamp","dock"],None);
    let entities=d.get(result.doc.current,"entities");
    let lamp=d.get(entities,"lamp-2");
    let flag=d.get(entities,"flag-3");
    return result.doc.error=="" && result.members==["lamp-2","dock-1"] &&
        d.fields(result.ids).map(fn(pair)=>pair.key)==["dock","lamp","flag"] &&
        d.text(lamp,"parent")=="hall" && d.text(d.get(lamp,"anchor"),"host")=="dock-1" &&
        d.text(flag,"parent")=="lamp-2" && d.get(lamp,"seed")==j.number("943955191") &&
        d.get(flag,"seed")==j.number("3461242651") && d.get(d.get(entities,"dock-1"),"seed")==j.number("2797864934") &&
        result.doc.past.map(fn(row)=>row.label).drop(4)==["Duplicate group"] && d.undo(result.doc).current==doc.current;
}
// d.derive('dock','lane',[{type:'post',key:'a/b'}]); console.log(g.copy(d,['dock']),d.entities().at(-1));
fn test_copy_generated()->Bool {
    let doc=scene();
    let id="@/dock/lane/a%2Fb";
    let base=d.create(doc,"post",[d.member("id",j.text(id)),d.member("parent",j.text("dock"))]);
    let post=d.get(d.get(base.current,"entities"),id);
    let detail=j.object([d.member("owner",j.text("dock")),d.member("rule",j.text("lane")),d.member("key",j.text("a/b"))]);
    let generated=d.overlay(post,[d.member("derived",detail)]);
    let draft=d.stage(d.begin(doc,"Generate lane"),d.Patch{metadata:[],upserts:[d.member(id,generated)],removed:[]});
    let ready=d.commit(draft);
    let result=s.copy(ready,["dock"],None);
    let copyId="@/dock-1/lane/a%2Fb";
    let clone=d.get(d.get(result.doc.current,"entities"),copyId);
    let orphan=s.copy(ready,[id],None);
    return result.doc.error=="" && d.text(result.ids,id)==copyId && d.text(clone,"parent")=="dock-1" &&
        d.text(d.get(clone,"derived"),"owner")=="dock-1" && d.get(clone,"seed")==j.number("271912101") &&
        orphan.doc.error=="Include the owner to duplicate generated details" && orphan.doc.current==ready.current;
}
