module StudioAuthorBillboards;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_properties.ink" as props;
import "portauthor_references.ink" as a;
import "portauthor_prefabs.ink" as p;
import "portauthor_scene_links.ink" as links;
import "portauthor_packs.ink" as data;

fn sources(instances:j.Json,targets:List<String>)->List<u32> {
    let keys=props.keys(instances);
    let parents=links.edges(instances);
    return p.billboardSources(parents.map(fn(row)=>row.at_or(0,length(keys))),keys.map(fn(id)=>links.has(targets,id)),p.dependencies(parents).at_or(0,[]));
}
fn target(row:links.Link,before:j.Json,after:j.Json)->j.Json {
    let origin=j.array(row.origin.map(fn(v)=>j.number(d.token(v))));
    return j.object([d.member("instance",j.text(row.id)),d.member("origin",origin),d.member("before",before),d.member("after",after),d.member("objects",links.objects(row))]);
}
pub fn plan(scene:j.Json,external:j.Json,request:j.Json)->links.Plan {
    if !a.only(request,["instances","selection","billboard"]) {return links.fail("Choose prefab instances and a billboard rule, or use null to clear it");}
    let value=d.get(request,"billboard");
    let rule=if value==j.null() && d.has(request,"billboard") {f.ok(j.null())} else {links.read(value)};
    if rule.error!="" {return links.fail(rule.error);}
    let selection=links.prefabSelection(scene,request);
    if selection.error!="" {return links.fail(selection.error);}
    let expanded=links.expand(scene,external);
    if expanded.error!="" {return links.fail(expanded.error);}
    return planRows(scene,expanded,selection,rule);
}
fn planRows(scene:j.Json,expanded:links.Links,selection:links.Choice,rule:d.View)->links.Plan {
    let instances=d.get(scene,"instances");
    let ids=props.keys(instances);
    let source=sources(instances,selection.ids);
    var changes:Buffer<j.Member>=Buffer.empty();
    var reports:Buffer<j.Json>=Buffer.empty();
    var conflicts:Buffer<j.Json>=Buffer.empty();
    for row in expanded.rows {
        let prior=d.get(instances,row.id);
        let ancestor=ids.at_or(source.at_or(a.slot(ids,row.id),length(ids)),"");
        if row.id==ancestor {
            let before=d.get(prior,"billboard");
            reports=reports.push(target(row,before,rule.snapshot));
            if d.has(prior,"mirror") {
                conflicts=conflicts.push(j.object([d.member("instance",j.text(row.id)),d.member("reason",j.text("edit-live-mirror-source")),d.member("source",j.text(links.parent(prior)))]));
            } else {
                if !data.equal(before,rule.snapshot) {
                    let next=if rule.snapshot==j.null() {links.without(prior,"billboard")} else {links.field(prior,"billboard",rule.snapshot)};
                    changes=changes.push(d.member(row.id,next));
                }
            }
        } else {
            if ancestor!="" {reports=reports.push(j.object([d.member("instance",j.text(row.id)),d.member("inheritedFrom",j.text(ancestor)),d.member("objects",links.objects(row))]));}
        }
    }
    let writes=changes.freeze();
    let patch=j.object([d.member("instances",d.overlay(instances,writes))]);
    return links.finish(links.report(scene,"ink-studio/prefab-billboard"),reports.freeze(),conflicts.freeze(),length(writes)>0,patch);
}
