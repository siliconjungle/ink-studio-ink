module StudioAuthorProperties;
import "std:json" as j;
import "portauthor_records.ink" as r;
import "portauthor_references.ink" as a;
import "portauthor_document.ink" as d;
import "portauthor_selection.ink" as trim;

record Project {definitions:j.Json,values:j.Json,error:String,}
record Resolved {values:j.Json,sources:j.Json,}
record Link {instance:String,properties:Resolved,}
record Combined {values:j.Json,differences:List<j.Json>,}
fn fail(error:String)->Project {return Project{definitions:j.object([]),values:j.object([]),error:error};}
fn mapAt(row:j.Json,key:String)->j.Json {return if d.has(row,key) {d.get(row,key)} else {j.object([])};}
fn keys(row:j.Json)->List<String> {return d.fields(row).map(fn(pair)=>pair.key);}
fn lower(row:j.Json)->f64 {return if d.has(row,"min") {d.number(d.get(row,"min"))} else {-1.7976931348623157e308f64};}
fn upper(row:j.Json)->f64 {return if d.has(row,"max") {d.number(d.get(row,"max"))} else {1.7976931348623157e308f64};}
fn definition(key:String,row:j.Json)->String {
    let kind=d.text(row,"type");
    let choices=a.items(d.get(row,"choices"));
    let names=trim.strings(choices);
    let status=r.definition(key,kind,r.propertyFields(kind,keys(row)),length(choices),length(names),
        length(names.filter(fn(v)=>v==""))==0,lower(row),upper(row));
    if status==1 {return string_concat("Invalid definition for custom property ",key);}
    if status==2 {return string_concat("Enum property ",string_concat(key," needs distinct string choices"));}
    if status==3 || (kind=="number" && (!is_finite(lower(row)) || !is_finite(upper(row)))) {
        return string_concat("Invalid number bounds for custom property ",key);
    }
    return "";
}
fn actual(v:j.Json)->String {
    if a.string(v) {return "string";}
    if j.as_boolean(v).fold(fn(value)=>true,fn(e)=>false) {return "boolean";}
    return if is_finite(d.number(v)) {"number"} else {""};
}
fn check(pair:j.Member,definitions:j.Json,label:String)->String {
    let key=pair.key;
    if !d.has(definitions,key) {return string_concat(label,string_concat(" uses unknown custom property ",key));}
    let row=d.get(definitions,key);
    let kind=d.text(row,"type");
    let member=length(a.items(d.get(row,"choices")).filter(fn(v)=>v==pair.value))!=0;
    if r.accepts(kind,actual(pair.value),d.number(pair.value),lower(row),upper(row),member) {return "";}
    let head=string_concat(label,string_concat(" property ",key));
    return string_concat(head,string_concat(" needs a valid ",string_concat(kind," value")));
}
pub fn validate(values:j.Json,definitions:j.Json,label:String)->String {
    if !d.object(values) {return string_concat(label," needs a map of custom property values");}
    var error:String="";
    for pair in d.fields(values) {if error=="" {error=check(pair,definitions,label);}}
    return error;
}
fn blank(text:String)->Bool {
    let empty=trim.Bounds{first:0,end:0,units:0};
    let scan=repeat_until(string_byte_len(text),empty,fn(b)=>b.end!=0,fn(i)=>fn(b)=>trim.scan(text,i,b));
    return scan.end==0;
}
pub fn project(scene:j.Json,env:j.Json)->Project {
    let named=a.string(d.get(scene,"customProperties"));
    if named && (blank(d.text(scene,"customProperties")) || !d.has(env,"customProperties")) {
        return fail("Load the named customProperties file before building");
    }
    let raw=mapAt(if named {env} else {scene},"customProperties");
    if !a.only(raw,["version","definitions","values"]) || (d.has(raw,"version") && d.number(d.get(raw,"version"))!=1f64) {
        return fail("Expected a version 1 customProperties document");
    }
    let defs=mapAt(raw,"definitions");
    if !d.object(defs) || !r.schemaSize(length(d.fields(defs))) {return fail("Expected a map of up to 256 property definitions");}
    var error:String="";
    for pair in d.fields(defs) {if error=="" {error=definition(pair.key,pair.value);}}
    let values=mapAt(raw,"values");
    if error=="" {error=validate(values,defs,"Project");}
    return if error=="" {Project{definitions:defs,values:values,error:""}} else {fail(error)};
}
pub fn resolve(project:Project,prefab:j.Json,instance:j.Json)->Resolved {
    let values=d.overlay(d.overlay(project.values,d.fields(prefab)),d.fields(instance));
    let names=keys(values);
    let layers=names.map(fn(key)=>r.Layer{project:d.has(project.values,key),prefab:d.has(prefab,key),instance:d.has(instance,key)});
    let sources=r.resolve(layers).map(fn(row)=>d.member(names.at_or(row.index,""),j.text(["project","prefab","instance"].at_or(row.scope,""))));
    return Resolved{values:values,sources:j.object(sources)};
}
pub fn patchMap(before:j.Json,changes:j.Json)->d.View {
    if !d.object(changes) {return d.View{snapshot:j.null(),error:"Custom property changes need a named map"};}
    let bad=keys(changes).filter(fn(k)=>!r.worldName(k));
    if length(bad)>0 {return d.View{snapshot:j.null(),error:string_concat("Invalid custom property name ",bad.at_or(0,""))};}
    let merged=d.overlay(before,d.fields(changes));
    let rows=d.fields(merged).filter(fn(row)=>!d.has(changes,row.key) || row.value!=j.null());
    return d.View{snapshot:j.object(rows),error:""};
}
pub fn stored(row:j.Json,values:j.Json)->j.Json {
    let order=r.stored(keys(row),length(d.fields(values)));
    return j.object(order.map(fn(k)=>d.member(k,if k=="properties" {values} else {d.get(row,k)})));
}
fn same(x:j.Json,y:j.Json)->Bool {return x==y || (is_finite(d.number(x)) && d.number(x)==d.number(y));}
fn value(row:Link,key:String,base:j.Json)->r.Value {
    let props=row.properties;
    return r.Value{scope:d.text(props.sources,key),same:d.has(props.values,key)==d.has(base,key) && same(d.get(props.values,key),d.get(base,key))};
}
fn difference(key:String,links:List<Link>)->j.Json {
    let rows=links.map(fn(row)=>j.object([d.member("instance",j.text(row.instance)),d.member("value",d.get(row.properties.values,key))]));
    return j.object([d.member("reason",j.text("different-module-property-values")),d.member("property",j.text(key)),d.member("instances",j.array(rows))]);
}
// Schema keys are ASCII world IDs. Sort by key before reporting conflicts.
pub fn combine(links:List<Link>)->Combined {
    let all=foldl(links,j.object([]),fn(row)=>fn(map)=>d.overlay(map,d.fields(row.properties.values)));
    let names=keys(all);
    let ordered=r.orderedKeys(names.map(fn(k)=>a.bytes(k))).map(fn(i)=>names.at_or(i,""));
    let first=links.map(fn(row)=>row.properties.values).at_or(0,j.object([]));
    let actions=r.combine(ordered.map(fn(k)=>links.map(fn(row)=>value(row,k,first))));
    var values:Buffer<j.Member>=Buffer.empty();
    var conflicts:Buffer<j.Json>=Buffer.empty();
    var i:u32=0;
    for key in ordered {
        if actions.at_or(i,0)==1 {values=values.push(d.member(key,d.get(first,key)));}
        if actions.at_or(i,0)==2 {conflicts=conflicts.push(difference(key,links));}
        i=i+1;
    }
    return Combined{values:j.object(values.freeze()),differences:conflicts.freeze()};
}

// The retained scene editor stores its scene in the document environment.
// Project edits and plain instance overrides share the same validation path.
pub fn plan(scene:j.Json,env:j.Json,instance:Option<String>,changes:j.Json)->d.View {
    let base=project(scene,env);
    if base.error!="" {return d.View{snapshot:scene,error:base.error};}
    let local=instance.fold(fn(id)=>true,fn(unit)=>false);
    let id=instance.fold(fn(key)=>key,fn(unit)=>"");
    let instances=d.get(scene,"instances");
    let entry=d.get(instances,id);
    if local && !d.has(instances,id) {return d.View{snapshot:scene,error:string_concat("Unknown prefab instance ",id)};}
    if local && d.has(entry,"mirror") {return d.View{snapshot:scene,error:"edit-live-mirror-source"};}
    if !local && a.string(d.get(scene,"customProperties")) {return d.View{snapshot:scene,error:"edit-project-properties-file"};}
    let before=if local {mapAt(entry,"properties")} else {base.values};
    let update=patchMap(before,changes);
    if update.error!="" {return d.View{snapshot:scene,error:update.error};}
    let label=if local {string_concat("Instance ",id)} else {"Project"};
    let error=validate(update.snapshot,base.definitions,label);
    if error!="" || update.snapshot==before {return d.View{snapshot:scene,error:error};}
    let projectData=j.object([d.member("version",j.number("1")),d.member("definitions",base.definitions),d.member("values",update.snapshot)]);
    let patch=if local {d.member("instances",d.overlay(instances,[d.member(id,stored(entry,update.snapshot))]))} else {d.member("customProperties",projectData)};
    return d.View{snapshot:d.overlay(scene,[patch]),error:""};
}
pub fn edit(doc:d.Editor,env:j.Json,instance:Option<String>,changes:j.Json)->d.Editor {
    let update=plan(d.get(doc.current,"environment"),env,instance,changes);
    if update.error!="" {return d.Editor{..doc,error:update.error};}
    let draft=if doc.label=="" {d.begin(doc,"Edit custom properties")} else {doc};
    let changed=d.stage(draft,d.Patch{metadata:[d.member("environment",update.snapshot)],upserts:[],removed:[]});
    return if doc.label=="" {d.commit(changed)} else {changed};
}
