module StudioAuthorSceneLayers;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_properties.ink" as props;
import "portauthor_references.ink" as a;
import "portauthor_prefabs.ink" as p;
import "portauthor_scene_links.ink" as s;
import "portauthor_edits.ink" as e;
import "portauthor_packs.ink" as data;

record Layers {branches:j.Json,members:j.Json,instances:List<String>,insertion:j.Json,error:String,}
fn fail(error:String)->Layers {return Layers{branches:j.object([]),members:j.object([]),instances:[],insertion:j.null(),error:error};}
fn boolean(value:j.Json)->Bool {return value==j.boolean(false) || value==j.boolean(true);}
fn valid(pair:j.Member,layers:j.Json)->Bool {
    let row=pair.value;
    return p.worldName(pair.key) && a.only(row,["parent","label","visible"]) &&
        (!d.has(row,"parent") || d.has(layers,d.text(row,"parent"))) && (!d.has(row,"visible") || boolean(d.get(row,"visible"))) &&
        (!d.has(row,"label") || f.label(d.text(row,"label"),160)!="");
}
fn validate(scene:j.Json,state:j.Json,layers:j.Json,members:j.Json)->String {
    if !a.only(state,["layers","members","insertion"]) || !d.object(layers) || !e.layerLimit(f64_from_u32(length(d.fields(layers)))) || !d.object(members) {
        return "Scene layers need a layer map and an optional placement membership map";
    }
    let bad=d.fields(layers).filter(fn(q)=>!valid(q,layers));
    if length(bad)>0 {return string_concat("Invalid scene layer ",string_concat(bad.at_or(0,d.member("",j.null())).key," or its parent"));}
    if d.has(state,"insertion") && !d.has(layers,d.text(state,"insertion")) {return string_concat("Unknown insertion layer ",d.display(state,"insertion"));}
    let instances=d.get(scene,"instances");
    let invalid=d.fields(members).filter(fn(q)=>!d.has(instances,q.key) || (q.value!=j.null() && !d.has(layers,f.string(q.value))));
    if length(invalid)>0 {return string_concat("Invalid layer membership for prefab instance ",invalid.at_or(0,d.member("",j.null())).key);}
    return "";
}
fn branchRow(raw:j.Json,ids:List<String>,layout:e.Layout,i:u32)->j.Member {
    let id=ids.at_or(i,"");
    let row=d.get(raw,id);
    let branch=layout.branches.at_or(i,e.Branch{path:[],effective:true});
    let path=j.array(branch.path.map(fn(index)=>j.text(ids.at_or(index,""))));
    return d.member(id,j.object([d.member("id",j.text(id)),d.member("label",j.text(s.name(row,"label",id))),d.member("parent",d.get(row,"parent")),
        d.member("visible",j.boolean(d.get(row,"visible")!=j.boolean(false))),d.member("effectiveVisible",j.boolean(branch.effective)),d.member("path",path)]));
}
fn membership(id:String,instances:j.Json,members:j.Json,ids:List<String>,layers:List<String>)->e.Member {
    return e.Member{parent:a.slot(ids,s.parent(d.get(instances,id))),direct:d.has(members,id),layer:a.slot(layers,d.text(members,id))};
}
fn inherit(instances:j.Json,members:j.Json,layers:List<String>)->d.View {
    if length(d.fields(members))==0 {return f.ok(j.object([]));}
    let layout=s.placements(instances,None);
    if layout.error!="" {return f.fail(layout.error);}
    let keys=props.keys(instances);
    let ids=p.dependencies(s.edges(instances)).at_or(0,[]).map(fn(i)=>keys.at_or(i,""));
    let slots=e.inherit(ids.map(fn(id)=>membership(id,instances,members,ids,layers)),length(layers));
    let names=layers.map(fn(id)=>j.text(id));
    return f.ok(j.object(ids.map_indexed(fn(i)=>fn(id)=>d.member(id,names.at_or(slots.at_or(i,length(layers)),j.null())))));
}
pub fn prepare(scene:j.Json)->Layers {
    let state=props.mapAt(scene,"sceneLayers");
    let layers=props.mapAt(state,"layers");
    let members=props.mapAt(state,"members");
    let issue=validate(scene,state,layers,members);
    if issue!="" {return fail(issue);}
    let names=props.keys(layers);
    let layout=e.layerTree(s.edges(layers),d.fields(layers).map(fn(q)=>d.get(q.value,"visible")!=j.boolean(false)));
    if length(layout.cycle)>0 {
        let at=layout.cycle.at_or(length(layout.cycle)-1,0);
        return fail(string_concat("Scene layer parent cycle at ",names.at_or(at,"")));
    }
    let branches=j.object(layout.order.map(fn(i)=>branchRow(layers,names,layout,i)));
    let instances=props.mapAt(scene,"instances");
    let resolved=inherit(instances,members,names);
    return Layers{branches:branches,members:resolved.snapshot,instances:props.keys(instances),insertion:d.get(state,"insertion"),error:resolved.error};
}
pub fn layerOf(layout:Layers,id:String)->j.Json {return d.get(layout.members,id);}
pub fn isVisible(layout:Layers,id:String)->Bool {
    return d.get(d.get(layout.branches,d.text(layout.members,id)),"effectiveVisible")!=j.boolean(false);
}
fn contains(layout:Layers,id:String,key:String,hidden:Bool)->Bool {
    let layer=d.text(layout.members,id);
    let path=f.strings(d.get(d.get(layout.branches,layer),"path"));
    return (hidden || isVisible(layout,id)) && (if key=="" {layer==""} else {s.has(path,key)});
}
pub fn branch(layout:Layers,layer:j.Json,includeHidden:Bool)->s.Choice {
    if layout.error!="" {return s.rejected(layout.error);}
    let key=f.string(layer);
    if layer!=j.null() && !d.has(layout.branches,key) {return s.rejected(string_concat("Unknown scene layer ",key));}
    return s.Choice{rows:[],ids:s.sorted(layout.instances.filter(fn(id)=>contains(layout,id,key,includeHidden))),error:""};
}
pub fn reconcile(scene:j.Json,instances:j.Json,source:Option<String>)->d.View {
    if !d.has(scene,"sceneLayers") {return f.ok(j.object([]));}
    let state=d.get(scene,"sceneLayers");
    let members=props.mapAt(state,"members");
    let previous=d.get(scene,"instances");
    let inserting=d.has(state,"insertion");
    let from=source.fold(fn(id)=>true,fn(unit)=>false);
    let layout=if !inserting && from {prepare(scene)} else {fail("")};
    if layout.error!="" {return f.fail(layout.error);}
    let layer=if inserting {d.get(state,"insertion")} else {layerOf(layout,source.fold(fn(id)=>id,fn(unit)=>""))};
    let kept=d.fields(members).filter(fn(q)=>d.has(instances,q.key));
    let added=props.keys(instances).filter(fn(id)=>!d.has(previous,id) && (inserting || from));
    let next=d.overlay(j.object(kept),added.map(fn(id)=>d.member(id,layer)));
    if data.equal(next,members) {return f.ok(j.object([]));}
    return f.ok(j.object([d.member("sceneLayers",s.field(state,"members",next))]));
}
record Hidden {instances:List<String>,solids:List<String>,meshes:List<String>,effects:List<u32>,error:String,}
pub fn visibility(scene:j.Json,links:List<s.Link>)->Option<Hidden> {
    if !d.has(scene,"sceneLayers") {return None;}
    let layout=prepare(scene);
    let hidden=links.filter(fn(row)=>!isVisible(layout,row.id));
    if length(hidden)==0 && layout.error=="" {return None;}
    var solids:List<String>=[];
    var meshes:List<String>=[];
    var effects:List<u32>=[];
    for row in hidden {
        for id in row.solids {if !s.has(solids,id) {solids=solids.concat([id]);}}
        for id in row.meshes {if !s.has(meshes,id) {meshes=meshes.concat([id]);}}
        effects=effects.concat(row.effects);
    }
    return Some(Hidden{instances:hidden.map(fn(row)=>row.id),solids:solids,meshes:meshes,effects:effects,error:layout.error});
}
fn tail(id:String,n:u32)->String {
    if string_byte_len(id)<=n {return "";}
    return string_slice(id,n,string_byte_len(id)).fold(fn(v)=>v,fn(unit)=>"");
}
fn prune(row:j.Json,ids:List<String>,parts:List<String>)->j.Json {
    let kept=f.strings(d.get(row,"parts")).filter(fn(id)=>e.keepPart(id,s.has(ids,tail(id,6)),s.has(parts,tail(id,5))));
    return s.field(row,"parts",j.array(kept.map(fn(id)=>j.text(id))));
}
pub fn visibleBreakables(spec:j.Json,authored:j.Json)->Option<j.Json> {
    let solids=f.values(spec,"solids");
    let ids=f.ids(solids).filter(fn(v)=>v!="");
    let parts=solids.map(fn(v)=>d.text(v,"part")).filter(fn(v)=>v!="");
    let groups=f.values(authored,"groups").map(fn(q)=>prune(q,ids,parts));
    if j.array(groups)==d.get(authored,"groups") {return Some(authored);}
    let survivors=groups.filter(fn(q)=>length(f.values(q,"parts"))>0);
    if length(survivors)==0 {return None;}
    let next=s.field(authored,"groups",j.array(survivors));
    if !d.has(authored,"links") {return Some(next);}
    let keys=f.ids(survivors);
    let links=f.values(authored,"links").filter(fn(v)=>length(f.strings(v).filter(fn(id)=>!s.has(keys,id)))==0);
    return Some(s.field(next,"links",j.array(links)));
}

fn allowed(action:String)->List<String> {
    if action=="inspect" || action=="insertion" {return ["action","layer"];}
    if action=="set" {return ["action","layer","label","visible","parent"];}
    if action=="move" {return ["action","layer","instances","selection","from"];}
    return [];
}
fn change(state:j.Json,req:j.Json,key:String)->j.Json {
    let layers=d.get(state,"layers");
    let patch=d.fields(req).filter(fn(q)=>q.key=="label" || q.key=="visible" || q.key=="parent");
    let next=d.overlay(d.get(layers,key),patch);
    let row=if d.has(req,"parent") && d.get(req,"parent")==j.null() {s.without(next,"parent")} else {next};
    return s.field(state,"layers",s.field(layers,key,row));
}
fn describe(row:s.Link,before:Layers,after:Layers)->j.Json {
    return j.object([d.member("instance",j.text(row.id)),d.member("beforeLayer",layerOf(before,row.id)),d.member("layer",layerOf(after,row.id)),
        d.member("beforeVisible",j.boolean(isVisible(before,row.id))),d.member("visible",j.boolean(isVisible(after,row.id))),d.member("objects",s.objects(row))]);
}
fn materialize(scene:j.Json,external:j.Json,before:Layers,header:j.Json,prior:j.Json,next:j.Json)->s.Plan {
    let current=if prior==next {before} else {prepare(s.field(scene,"sceneLayers",next))};
    if current.error!="" {
        let conflict=j.object([d.member("reason",j.text("invalid-layers")),d.member("problem",j.text(current.error))]);
        return s.finish(header,[],[conflict],false,j.null());
    }
    let expanded=s.expand(scene,external);
    if expanded.error!="" {return s.fail(expanded.error);}
    let rows=expanded.rows.map(fn(row)=>describe(row,before,current));
    let branches=j.array(d.fields(current.branches).map(fn(q)=>q.value));
    let summary=d.overlay(header,[d.member("layers",branches),d.member("insertion",current.insertion)]);
    let changed=!data.equal(prior,next);
    let patch=if changed {j.object([d.member("sceneLayers",next)])} else {j.object([])};
    return s.finish(summary,rows,[],changed,patch);
}
fn move(scene:j.Json,external:j.Json,before:Layers,header:j.Json,prior:j.Json,req:j.Json)->s.Plan {
    if d.has(req,"from") && (d.has(req,"instances") || d.has(req,"selection")) {
        return s.fail("Choose a source layer branch, explicit instance IDs, or a saved prefab selection");
    }
    let selected=if d.has(req,"from") {branch(before,d.get(req,"from"),true)} else {s.prefabSelection(scene,req)};
    if selected.error!="" {return s.fail(selected.error);}
    let members=d.get(prior,"members");
    let layer=d.get(req,"layer");
    let moved=selected.ids.filter(fn(id)=>layerOf(before,id)!=layer || !d.has(members,id));
    let report=s.field(header,"moved",j.array(moved.map(fn(id)=>j.text(id))));
    let next=d.overlay(members,selected.ids.map(fn(id)=>d.member(id,layer)));
    return materialize(scene,external,before,report,prior,s.field(prior,"members",next));
}
// Centering and scoped measurement need a full scene geometry provider.
pub fn plan(scene:j.Json,external:j.Json,req:j.Json)->s.Plan {
    let action=s.name(req,"action","inspect");
    let layer=d.get(req,"layer");
    let key=f.string(layer);
    if length(allowed(action))==0 || !a.only(req,allowed(action)) || (action!="inspect" &&
        (!d.has(req,"layer") || (!p.worldName(key) && (layer!=j.null() || action=="set")))) {
        return s.fail("Inspect, organize, center, or set origins for a scene layer");
    }
    let before=prepare(scene);
    if before.error!="" {return s.fail(before.error);}
    let line=s.field(s.report(scene,"ink-studio/scene-layers"),"action",j.text(action));
    let header=if d.has(req,"layer") {s.field(line,"layer",layer)} else {line};
    let state=props.mapAt(scene,"sceneLayers");
    let prior=d.overlay(state,[d.member("layers",props.mapAt(state,"layers")),d.member("members",props.mapAt(state,"members"))]);
    if action=="set" {return materialize(scene,external,before,header,prior,change(prior,req,key));}
    if layer!=j.null() && !d.has(before.branches,key) {
        return s.finish(header,[],[j.object([d.member("reason",j.text("unknown-layer")),d.member("layer",layer)])],false,j.null());
    }
    if action=="move" {return move(scene,external,before,header,prior,req);}
    if action=="inspect" && d.has(req,"layer") {return s.fail("Scoped layer inspection needs scene geometry");}
    let next=if action=="inspect" {prior} else {if layer==j.null() {s.without(prior,"insertion")} else {s.field(prior,"insertion",layer)}};
    return materialize(scene,external,before,header,prior,next);
}

// A visual scene remains a single authoring document field. This preserves
// unrelated scene data and makes a combined layer and billboard edit atomic.
pub fn install(editor:d.Editor,scene:j.Json,external:j.Json)->d.Editor {
    if !d.object(scene) {return d.Editor{..editor,error:"Expected a visual scene"};}
    let layout=prepare(scene);
    if layout.error!="" {return d.Editor{..editor,error:layout.error};}
    let expanded=s.expand(scene,external);
    if expanded.error!="" {return d.Editor{..editor,error:expanded.error};}
    let draft=if editor.label=="" {d.begin(editor,"Install visual scene")} else {editor};
    let staged=d.stage(draft,d.Patch{metadata:[d.member("visualScene",scene)],upserts:[],removed:[]});
    return if editor.label=="" {d.commit(staged)} else {staged};
}
pub fn replaceInstances(editor:d.Editor,instances:j.Json,source:Option<String>,external:j.Json)->d.Editor {
    let scene=s.snapshot(editor);
    if !d.object(scene) {return d.Editor{..editor,error:"Open a visual scene before editing"};}
    let patch=reconcile(scene,instances,source);
    if patch.error!="" {return d.Editor{..editor,error:patch.error};}
    let next=d.overlay(s.field(scene,"instances",instances),d.fields(patch.snapshot));
    return install(editor,next,external);
}
