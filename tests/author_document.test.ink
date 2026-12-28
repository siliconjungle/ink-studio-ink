module Studio.AuthorDocument;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_records.ink" as r;
import "std:json" as j;

// Use A from author_keys.test.ink with the same original pin.
// const doc=A.document(null,{historyLimit:2});
// doc.create('hall',{id:"west/hall"});
// const [id]=doc.derive("west/hall","🌲 wall",[{type:'pane',key:"x%#!'()*-_.~"}]);
// const view=doc.snapshot(); console.log(JSON.stringify(view));
// The editor bridge receives full entity replacements, as returned by
// doc.get after the commands below. Keep the original field and key order.
fn paneId()->String {return r.derived("west/hall","🌲 wall","x%#!'()*-_.~");}
fn entity(id:String,kind:String,parent:j.Json,params:j.Json,overrides:j.Json)->List<j.Member> {
    let seed=if kind=="hall" {"2703757884"} else {"2985522395"};
    return [d.member("id",j.text(id)),d.member("type",j.text(kind)),d.member("seed",j.number(seed)),
        d.member("parent",parent),d.member("styleRef",j.null()),d.member("anchor",j.null()),
        d.member("parameters",params),d.member("overrides",overrides)];
}
fn hall()->j.Member {
    return d.member("west/hall",j.object(entity("west/hall","hall",j.null(),j.object([]),j.object([]))));
}
fn pane(moved:Bool)->j.Member {
    let params=if moved {j.object([d.member("x",j.number("4"))])} else {j.object([])};
    let overrides=if moved {j.object([d.member("parameters",params)])} else {j.object([])};
    let row=entity(paneId(),"pane",j.text("west/hall"),params,overrides);
    let generated=j.object([d.member("owner",j.text("west/hall")),d.member("rule",j.text("🌲 wall")),d.member("key",j.text("x%#!'()*-_.~"))]);
    return d.member(paneId(),j.object(row.concat([d.member("derived",generated)])));
}
fn edit(row:j.Member)->d.Patch {return d.Patch{metadata:[],upserts:[row],removed:[]};}
fn scene()->d.Editor {
    let root=d.create(d.empty(2),"hall",[d.member("id",j.text("west/hall"))]);
    return d.commit(d.stage(d.begin(root,"Generate 🌲 wall"),edit(pane(false))));
}
fn winter()->j.Member {return d.member("environment",j.object([d.member("season",j.text("Winter"))]));}
fn test_retained_patch()->Bool {
    // A.data.patchDocumentView(view,{metadata:{environment:{season:'Winter'}},upserts:{[id]:view.entities[id]},removed:[id]})
    let before=d.documentView(scene().current);
    let next=d.patchDocumentView(before,d.Patch{metadata:[winter()],upserts:[pane(false)],removed:[paneId()]});
    return before.error=="" && next.error=="" && d.get(next.snapshot,"environment")==winter().value &&
        d.get(next.snapshot,"entities")==j.object([hall()]) && d.get(before.snapshot,"entities")==j.object([hall(),pane(false)]);
}
fn test_dependencies()->Bool {
    // A.data.patchDocumentView(view,{removed:['west/hall']}) throws.
    // Replacing the hall with {...doc.get('west/hall'),anchor:{host:id,surface:'roof',uv:[0,1]}} also throws.
    let s=scene();
    let missing=d.Patch{metadata:[],upserts:[],removed:["west/hall"]};
    let invalid=d.patchDocumentView(d.documentView(s.current),missing);
    let anchor=j.object([d.member("host",j.text(paneId())),d.member("surface",j.text("roof")),d.member("uv",j.array([j.number("0"),j.number("1")]))]);
    let root=d.overlay(hall().value,[d.member("anchor",anchor)]);
    let cycle=d.stage(d.begin(s,"Reparent"),edit(d.member("west/hall",root)));
    let failed=d.commit(cycle);
    return invalid.error==string_concat("Missing or self parent: ",paneId()) &&
        d.validate(cycle.current)=="Cyclic parent, anchor or ownership at west/hall" &&
        failed.error=="Cyclic parent, anchor or ownership at west/hall" && failed.current==s.current && failed.label=="" &&
        failed.revision==2f64 && failed.past==s.past;
}
fn test_history_branch()->Bool {
    // doc.begin('Fit pane'); doc.update(id,{parameters:{x:4}}); doc.setEnvironment({season:'Winter'}); doc.commit();
    // doc.undo(); doc.begin(); doc.commit(); doc.redo(); doc.undo(); doc.remove('west/hall');
    // Print doc.history(), doc.snapshot(), doc.revision() after each step.
    let s=scene();
    let first=d.stage(d.begin(s,"Fit pane"),edit(pane(true)));
    let fit=d.commit(d.stage(first,d.Patch{metadata:[winter()],upserts:[],removed:[]}));
    let undone=d.undo(fit);
    let noop=d.commit(d.begin(undone,""));
    let again=d.redo(noop);
    let branch=d.remove(d.undo(again),"west/hall");
    return fit.error=="" && fit.revision==3f64 && fit.past.map(fn(row)=>row.label)==["Generate 🌲 wall","Fit pane"] &&
        undone.current==s.current && noop==undone && noop.revision==4f64 && noop.future.map(fn(row)=>row.label)==["Fit pane"] &&
        again.revision==5f64 && d.get(again.current,"entities")==j.object([hall(),pane(true)]) &&
        d.get(again.current,"environment")==winter().value && branch.revision==7f64 && d.get(branch.current,"entities")==j.object([]) &&
        branch.past.map(fn(row)=>row.label)==["Generate 🌲 wall","Remove west/hall"] && d.redo(branch)==branch;
}

// const doc=A.document(null,{historyLimit:2}); doc.create('hall',{id:'hall-1'}); doc.create('hall');
// doc.undo(); doc.begin('Sketch'); doc.create('tree',{id:'oak'}); const t=doc.exportSession();
// const e=A.document(null,{historyLimit:2}); e.restoreSession(t); try{e.undo()}catch(err){console.log(err.message)}
// e.cancel(); e.redo(); console.log(e.revision(),e.entities().map(v=>v.id));
fn test_restore_with_draft()->Bool {
    let a=d.create(d.empty(2),"hall",[d.member("id",j.text("hall-1"))]);
    let b=d.create(a,"hall",[]);
    let draft=d.create(d.begin(d.undo(b),"Sketch"),"tree",[d.member("id",j.text("oak"))]);
    let saved=d.exportSession(draft);
    let restored=d.restoreSession(d.empty(2),saved);
    let rejected=d.restoreSession(d.empty(1),saved);
    let again=d.redo(d.cancel(restored));
    let rows=d.get(again.current,"entities");
    return saved.current==a.current && saved.revision==3f64 && d.get(saved.current,"nextId")==j.number("1") &&
        restored==draft && restored.label=="Sketch" && d.get(d.get(d.get(restored.current,"entities"),"oak"),"seed")==j.number("1450407694") &&
        d.undo(restored).error=="Finish the active transaction before undo" && rejected.error=="Invalid authoring session or incompatible history limit" &&
        again.revision==4f64 && again.current==b.current && d.get(again.current,"nextId")==j.number("3") &&
        d.fields(rows).map(fn(row)=>row.key)==["hall-1","hall-2"] && d.get(d.get(rows,"hall-2"),"seed")==j.number("2263080849");
}

// doc.remove(id); console.log(doc.get('west/hall').overrides);
// doc.allow("west/hall","🌲 wall","x%#!'()*-_.~"); console.log(doc.get('west/hall').overrides,doc.revision());
fn blocked(s:d.Editor)->j.Json {
    return d.get(d.get(d.get(d.get(s.current,"entities"),"west/hall"),"overrides"),"suppressed");
}
fn test_generated_slot_memory()->Bool {
    let s=scene();
    let removed=d.remove(s,paneId());
    let allowed=d.allow(removed,"west/hall","🌲 wall","x%#!'()*-_.~");
    let key="[\"🌲 wall\",\"x%#!'()*-_.~\"]";
    return blocked(removed)==j.object([d.member(key,j.boolean(true))]) && !d.has(d.get(removed.current,"entities"),paneId()) &&
        d.undo(removed).current==s.current && blocked(allowed)==j.object([]) && allowed.revision==4f64 &&
        allowed.past.map(fn(row)=>row.label)==[string_concat("Remove ",paneId()),"Restore generated slot"];
}
