module Studio.AuthorProperties;
import "../src/portauthor_properties.ink" as c;
import "../src/portauthor_document.ink" as d;
import "std:json" as j;

// Use C=A.customProperties in the pinned Node probe in author_references.test.ink.
// const schema={version:1,definitions:{wet:{type:'boolean'},mood:{type:'enum',choices:['day','night']},height:{type:'number',min:0,max:8}},values:{wet:false,mood:'day'}};
// const p=C.project({customProperties:schema}); console.log(C.resolve(p,{height:4,mood:'night'},{height:8}));
fn field(k:String,v:j.Json)->j.Json {return j.object([d.member(k,v)]);}
fn height(n:String)->j.Json {return field("height",j.number(n));}
fn scene()->j.Json {
    let mood=j.object([d.member("type",j.text("enum")),d.member("choices",j.array([j.text("day"),j.text("night")]))]);
    let size=j.object([d.member("type",j.text("number")),d.member("min",j.number("0")),d.member("max",j.number("8"))]);
    let defs=j.object([d.member("wet",field("type",j.text("boolean"))),d.member("mood",mood),d.member("height",size)]);
    let values=j.object([d.member("wet",j.boolean(false)),d.member("mood",j.text("day"))]);
    let schema=j.object([d.member("version",j.number("1")),d.member("definitions",defs),d.member("values",values)]);
    return j.object([d.member("customProperties",schema),d.member("instances",field("jetty",field("prefab",j.text("dock"))))]);
}
fn test_precedence()->Bool {
    let p=c.project(scene(),j.object([]));
    let resolved=c.resolve(p,d.overlay(height("4"),[d.member("mood",j.text("night"))]),height("8"));
    let named=field("customProperties",j.text("project.json"));
    return p.error=="" && c.project(named,scene())==p && c.project(named,j.object([])).error=="Load the named customProperties file before building" &&
        d.get(resolved.values,"wet")==j.boolean(false) && d.text(resolved.values,"mood")=="night" && d.get(resolved.values,"height")==j.number("8") &&
        resolved.sources==j.object([d.member("wet",j.text("project")),d.member("mood",j.text("prefab")),d.member("height",j.text("instance"))]) &&
        c.validate(height("9"),p.definitions,"Dock")=="Dock property height needs a valid number value" &&
        c.validate(field("wet",j.number("0")),p.definitions,"Dock")=="Dock property wet needs a valid boolean value";
}
fn test_remove_override()->Bool {
    let p=c.project(scene(),j.object([]));
    let updated=c.patchMap(p.values,j.object([d.member("wet",j.null()),d.member("height",j.number("0"))]));
    let row=j.object([d.member("id",j.number("4")),d.member("properties",p.values)]);
    return updated.snapshot==j.object([d.member("mood",j.text("day")),d.member("height",j.number("0"))]) &&
        c.stored(row,j.object([]))==field("id",j.number("4")) && c.patchMap(p.values,field("bad id",j.null())).error=="Invalid custom property name bad id";
}
fn test_combine()->Bool {
    let p=c.project(scene(),j.object([]));
    let first=c.resolve(p,j.object([]),height("8"));
    let next=c.resolve(p,d.overlay(height("8"),[d.member("mood",j.text("night"))]),j.object([]));
    let combined=c.combine([c.Link{instance:"a",properties:first},c.Link{instance:"b",properties:next}]);
    let issue=combined.differences.at_or(0,j.null());
    let rows=j.array([j.object([d.member("instance",j.text("a")),d.member("value",j.text("day"))]),
        j.object([d.member("instance",j.text("b")),d.member("value",j.text("night"))])]);
    return combined.values==height("8") && length(combined.differences)==1 && d.text(issue,"property")=="mood" &&
        d.text(issue,"reason")=="different-module-property-values" && d.get(issue,"instances")==rows;
}
fn test_retained_override()->Bool {
    let base=d.empty(3);
    let doc=d.document(d.documentView(d.overlay(base.current,[d.member("environment",scene())])),3);
    let env=j.object([]);
    let target:Option<String>=Some("jetty");
    let planned=c.plan(scene(),env,target,height("8"));
    let next=c.edit(doc,env,target,height("8"));
    let rejected=c.edit(next,env,target,height("9"));
    let clear=c.edit(next,env,target,field("height",j.null()));
    return next.revision==1f64 && d.get(next.current,"environment")==planned.snapshot &&
        d.get(d.get(d.get(planned.snapshot,"instances"),"jetty"),"properties")==height("8") &&
        rejected.error=="Instance jetty property height needs a valid number value" && rejected.current==next.current && rejected.past==next.past &&
        clear.current==doc.current && d.undo(clear).current==next.current;
}
