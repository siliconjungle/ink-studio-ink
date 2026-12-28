module StudioAuthorPrefabReview;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_references.ink" as a;
import "portauthor_properties.ink" as props;
import "portauthor_packs.ink" as packs;
import "portauthor_paths.ink" as paths;
import "portauthor_assets.ink" as assets;
import "portauthor_records.ink" as r;
import "portauthor_scene_links.ink" as scene;
import "portauthor_tile_palette.ink" as m;
import "portauthor_prefabs.ink" as p;
import "portgraph_groups.ink" as g;

fn union(left:List<String>,right:List<String>)->List<String> {
    return scene.sorted(left.concat(right.filter(fn(key)=>!m.has(left,key))));
}
fn checkSection(definition:j.Json,section:j.Member)->String {
    let table=section.key;
    if !m.has(["solids","parts","groups","motion","effects","topologyMeshes"],table) || !d.object(section.value) {
        return string_concat("Invalid procedural identity section ",table);
    }
    let members=d.get(definition,table);
    let invalid=d.fields(section.value).filter(fn(v)=>!p.worldName(v.key) || !d.has(members,v.key) ||
        (v.value!=j.null() && (!p.worldName(f.string(v.value)) || f.string(v.value)==v.key)));
    if length(invalid)==0 {return "";}
    let id=invalid.at_or(0,d.member("",j.null())).key;
    return string_concat("Invalid procedural identity or split source for ",string_concat(table,string_concat("/",id)));
}
fn validate(definition:j.Json)->String {
    if !d.object(definition) {return "Procedural identity review needs two prefab definitions of the same kind";}
    if !d.has(definition,"generation") {return "";}
    let raw=d.get(definition,"generation");
    let sections=d.get(raw,"sections");
    if !a.only(raw,["version","model","sections"]) || f.number(raw,"version")!=1f64 || !p.worldName(d.text(raw,"model")) || !d.object(sections) {
        return "Invalid procedural part identities";
    }
    return d.fields(sections).map(fn(row)=>checkSection(definition,row)).filter(fn(s)=>s!="").at_or(0,"");
}
fn tracked(definition:j.Json)->j.Json {return d.get(d.get(definition,"generation"),"sections");}
fn model(definition:j.Json)->String {return d.text(d.get(definition,"generation"),"model");}
record Part {section:j.Json,conflicts:List<j.Json>,}
fn entry(review:g.Review,children:List<u32>,ids:List<String>)->j.Member {
    let base=j.object([m.text("status",review.status)]);
    let names=children.take(review.stop).drop(review.start).map(fn(index)=>ids.at_or(index,""));
    let split=m.optional(base,"descendants",m.strings(names),length(names)>0);
    return d.member(ids.at_or(review.slot,""),m.optional(split,"reason",j.text(review.reason),review.reason!=""));
}
fn section(before:j.Json,after:j.Json,table:String)->Part {
    let left=d.get(tracked(before),table);
    let right=d.get(tracked(after),table);
    let ids=union(props.keys(d.get(before,table)),props.keys(d.get(after,table)));
    let members=ids.map(fn(id)=>g.Member{existed:d.has(d.get(before,table),id),survives:d.has(d.get(after,table),id),
        tracked:d.has(left,id),next:d.has(right,id),parent:a.slot(ids,d.text(right,id))});
    let prior=d.has(before,"generation");
    let report=g.graph_review(members,ids.map_indexed(fn(i)=>fn(name)=>i),prior,prior && model(before)!=model(after));
    let entries=report.rows.map(fn(row)=>entry(row,report.children,ids));
    let conflicts=report.rows.filter(fn(row)=>row.reason!="").map(fn(row)=>j.object([m.text("table",table),m.text("id",ids.at_or(row.slot,"")),m.text("reason",row.reason)]));
    return Part{section:j.object(entries),conflicts:conflicts};
}
fn comparison(before:j.Json,after:j.Json)->j.Json {
    let tables=union(props.keys(tracked(before)),props.keys(tracked(after)));
    var sections:List<j.Member>=[];
    var conflicts:List<j.Json>=[];
    for table in tables {
        let report=section(before,after,table);
        sections=sections.concat([d.member(table,report.section)]);
        conflicts=conflicts.concat(report.conflicts);
    }
    let base=j.object([d.member("ok",j.boolean(length(conflicts)==0)),d.member("from",m.defaults(before,"revision",m.integer(1))),
        d.member("to",m.defaults(after,"revision",m.integer(1)))]);
    let prior=m.optional(base,"fromModel",j.text(model(before)),d.has(before,"generation"));
    let next=m.optional(prior,"model",j.text(model(after)),d.has(after,"generation"));
    return d.overlay(next,[d.member("sections",j.object(sections)),d.member("conflicts",j.array(conflicts))]);
}
fn slice(value:String,start:u32,end:u32)->String {return string_slice(value,start,end).fold(fn(v)=>v,fn(e)=>"");}
record Cursor {start:u32,part:String,rows:List<j.Json>,valid:Bool,}
fn advance(text:String,i:u32,state:Cursor)->Cursor {
    let c=r.byteAt(text,i);
    if i<state.start || (c!=47 && c!=126) {return state;}
    let part=string_concat(state.part,slice(text,state.start,i));
    if c==47 {return Cursor{start:i+1,rows:state.rows.concat([j.text(part)]),part:"",valid:true};}
    let next=r.byteAt(text,i+1);
    return Cursor{..state,start:i+2,part:string_concat(part,if next==48 {"~"} else {"/"}),valid:next==48 || next==49};
}
fn pointer(text:String)->Result<List<j.Json>,String> {
    let error="Expected a JSON Pointer or path array";
    if r.byteAt(text,0)!=47 {return Err(error);}
    let initial=Cursor{start:1,part:"",rows:[],valid:true};
    let done=repeat_until(string_byte_len(text),initial,fn(v)=>!v.valid,fn(i)=>fn(v)=>advance(text,i,v));
    if !done.valid {return Err(error);}
    return Ok(done.rows.concat([j.text(string_concat(done.part,slice(text,done.start,string_byte_len(text))))]));
}
fn selector(value:j.Json)->Result<List<j.Json>,String> {
    let parsed:Result<List<j.Json>,String>=if a.string(value) {pointer(f.string(value))} else {Ok(a.items(value))};
    let path=parsed?;
    if length(path)==0 || length(path)>64 || length(path.filter(fn(v)=>!r.named(f.string(v)) && !paths.pathNumber(d.number(v))))>0 {
        return Err("Invalid edit path");
    }
    return Ok(path);
}
fn key(path:List<j.Json>,index:u32)->String {
    let v=path.at_or(index,j.null());
    return if a.string(v) {f.string(v)} else {if is_finite(d.number(v)) {d.token(d.number(v))} else {""}};
}
fn overrideRow(value:j.Json,generation:j.Json,after:j.Json)->Result<j.Json,String> {
    let path=selector(d.get(value,"path"))?;
    let table=key(path,0);
    let id=key(path,1);
    let source=d.get(d.get(d.get(generation,"sections"),table),id);
    let result=p.review(true,[p.Override{status:d.text(source,"status"),exists:d.has(d.get(after,table),id)}]);
    let row=j.object([d.member("path",j.array(path)),m.text("status",result.statuses.at_or(0,""))]);
    return Ok(m.optional(row,"descendants",d.get(source,"descendants"),d.has(source,"descendants")));
}
fn instanceReview(id:String,raw:j.Json,before:j.Json,after:j.Json)->d.View {
    let error=validate(before);
    if error!="" {return f.fail(error);}
    let issue=validate(after);
    if issue!="" {return f.fail(issue);}
    let generation=comparison(before,after);
    let edits=f.values(raw,"overrides").map(fn(row)=>overrideRow(row,generation,after).fold(fn(v)=>f.ok(v),fn(e)=>f.fail(e)));
    let errors=edits.filter(fn(row)=>row.error!="");
    if length(errors)>0 {return errors.at_or(0,f.fail(""));}
    let rows=edits.map(fn(row)=>row.snapshot);
    let ok=d.get(generation,"ok")==j.boolean(true) && length(rows.filter(fn(row)=>d.text(row,"status")!="preserved"))==0;
    return f.ok(j.object([m.text("instance",id),m.text("prefab",d.text(raw,"prefab")),d.member("generation",generation),
        d.member("overrides",j.array(rows)),d.member("ok",j.boolean(ok))]));
}
fn instance(rows:j.Json,raw:j.Json)->j.Json {
    return if d.has(raw,"mirror") {d.get(rows,d.text(d.get(raw,"mirror"),"source"))} else {raw};
}
fn inspectPair(pair:j.Member,rows:j.Json,local:j.Json,before:j.Json,after:j.Json)->d.View {
    let raw=instance(rows,pair.value);
    let id=d.text(raw,"prefab");
    let prior=m.defaults(local,id,d.get(before,id));
    let next=m.defaults(local,id,d.get(after,id));
    if prior==j.null() || next==j.null() || (!d.has(prior,"generation") && !d.has(next,"generation")) || packs.equal(prior,next) {
        return f.ok(j.null());
    }
    return instanceReview(pair.key,raw,prior,next);
}
pub fn review(source:j.Json,before:j.Json,after:j.Json)->d.View {
    let rows=d.get(source,"instances");
    let local=d.get(source,"prefabs");
    let results=d.fields(rows).map(fn(pair)=>inspectPair(pair,rows,local,before,after));
    let errors=results.filter(fn(v)=>v.error!="");
    if length(errors)>0 {return errors.at_or(0,f.fail(""));}
    return f.ok(j.array(results.map(fn(v)=>v.snapshot).filter(fn(row)=>row!=j.null())));
}

// A resolved link is keyed by instance ID, with the ordered member maps
// from its resolved definition. The mapper runs only on original addresses.
record Address {instance:String,table:String,name:String,}
pub fn resolved(source:j.Json,library:j.Json)->j.Json {
    let instances=d.get(source,"instances");
    let definitions=d.overlay(library,d.fields(d.get(source,"prefabs")));
    return j.object(d.fields(instances).map(fn(pair)=>d.member(pair.key,d.get(definitions,d.text(instance(instances,pair.value),"prefab")))));
}
fn order(links:j.Json,table:String)->List<Address> {
    var out:List<Address>=[];
    for pair in d.fields(links) {
        let names=props.keys(d.get(pair.value,table));
        out=out.concat(names.map(fn(name)=>Address{instance:pair.key,table:table,name:name}));
    }
    return out;
}
fn prefix(source:j.Json,table:String)->List<Address> {
    return f.values(source,table).map_indexed(fn(i)=>fn(v)=>Address{instance:"",table:table,name:d.token(f64_from_u32(i))});
}
fn address(rows:List<Address>,index:String)->Address {
    let missing=Address{instance:"",table:"",name:""};
    if string_byte_len(index)>10 {return missing;}
    let number=f64_from_decimal(index).fold(fn(v)=>v,fn(unit)=>-1f64);
    if number<0f64 || number>=f64_from_u32(length(rows)) {return missing;}
    return rows.at_or(assets.word(number),missing);
}
fn moved(group:p.IndexGroup,targets:List<List<j.Json>>,left:List<Address>,right:List<Address>)->List<j.Json> {
    let pathsForTable=group.rows.map(fn(i)=>targets.at_or(i,[]));
    let indices=pathsForTable.map(fn(path)=>key(path,1));
    let changes=p.moved(indices.map(fn(index)=>address(left,index)==address(right,index)));
    return changes.map(fn(i)=>j.object([m.text("reason","indexed-parameter-target-moved"),d.member("path",j.array(pathsForTable.at_or(i,[])))]));
}
fn groups(source:j.Json)->d.View {
    let entries=f.values(d.get(source,"parameterBindings"),"bindings");
    let parsed=entries.map(fn(row)=>selector(d.get(row,"path")).fold(fn(v)=>f.ok(j.array(v)),fn(e)=>f.fail(e)));
    let errors=parsed.filter(fn(v)=>v.error!="");
    if length(errors)>0 {return errors.at_or(0,f.fail(""));}
    return f.ok(j.array(parsed.map(fn(v)=>v.snapshot)));
}
fn grouped(targets:List<List<j.Json>>)->List<p.IndexGroup> {
    return p.indexed(targets.map(fn(path)=>p.Address{table:key(path,0),key:key(path,1)}));
}
fn compareGroup(group:p.IndexGroup,targets:List<List<j.Json>>,source:j.Json,left:List<Address>,after:j.Json)->List<j.Json> {
    let base=prefix(source,group.table);
    return moved(group,targets,base.concat(left),base.concat(order(after,group.table)));
}
pub fn indexedTargets(source:j.Json,before:j.Json,after:j.Json,mapper:fn(Address)->Address)->d.View {
    let program=groups(source);
    if program.error!="" {return program;}
    let targets=a.items(program.snapshot).map(fn(v)=>a.items(v));
    var conflicts:List<j.Json>=[];
    for group in grouped(targets) {
        let left=order(before,group.table).map(fn(v)=>mapper(v));
        conflicts=conflicts.concat(compareGroup(group,targets,source,left,after));
    }
    return f.ok(j.array(conflicts));
}
pub fn inspect(editor:d.Editor,before:j.Json,after:j.Json)->d.View {
    let source=scene.snapshot(editor);
    let changes=review(source,before,after);
    if changes.error!="" {return changes;}
    let prior=resolved(source,before);
    let next=resolved(source,after);
    let targets=indexedTargets(source,prior,next,fn(v)=>v);
    if targets.error!="" {return targets;}
    return f.ok(j.object([d.member("instances",changes.snapshot),d.member("conflicts",targets.snapshot)]));
}
