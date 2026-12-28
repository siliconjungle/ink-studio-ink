module StudioAuthorArchive;
import "portauthor_mutations.ink" as edits;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_exchange.ink" as x;
import "portauthor_references.ink" as refs;
import "portauthor_properties.ink" as props;
import "portauthor_portable.ink" as paths;
import "portauthor_paths.ink" as p;
import "portauthor_revisions.ink" as rev;
import "portauthor_records.ink" as bytes;
import "portauthor_assets.ink" as assets;

// Typed version 4 interchange. The host decodes structured file data to
// Json, preserving opaque UTF-8 and base64 resources as strings. Decoding,
// raw byte budgets and digest computation belong to the byte adapter.
record Project {metadata:j.Json,snapshot:j.Json,story:x.Story,}
fn digest(value:String)->Bool {return string_byte_len(value)==64 && p.digest(refs.bytes(value));}
fn headers(raw:j.Json)->String {
    if !d.object(raw) {return "Expected a project scene or asset JSON object";}
    if d.text(raw,"format")!="ink-studio/project-bundle" || d.number(d.get(raw,"version"))!=4f64 {
        return "Unsupported Ink Studio project bundle version";
    }
    let project=d.get(raw,"project");
    let toolkit=d.get(raw,"toolkit");
    let files=d.get(raw,"files");
    if !refs.string(d.get(project,"id")) || !rev.revision(d.number(d.get(project,"revision"))) ||
        !refs.string(d.get(toolkit,"version")) || !digest(d.text(toolkit,"sourceHash")) ||
        !d.object(files) || !d.object(props.mapAt(raw,"attachments")) || !d.object(props.mapAt(raw,"atlases")) {
        return "Invalid project version information or file table";
    }
    let entry=d.text(raw,"entry");
    if length(d.fields(files))>4096 || !x.jsonName(entry) || !d.has(files,entry) {
        return "A project needs a JSON scene entry and a bounded file table";
    }
    return "";
}
fn lower(value:String)->String {
    return repeat_until(string_byte_len(value),"",fn(s)=>false,fn(i)=>fn(s)=>string_concat(s,
        if bytes.byteAt(value,i)<128 {refs.lower(value,i)} else {d.quotedByte(value,i)}));
}
fn base64(value:String)->Bool {
    let n=string_byte_len(value);
    if rem_or(n,4,0)!=0 {return false;}
    if n==0 {return true;}
    let pad:u32=if bytes.byteAt(value,n-1)==61 {if bytes.byteAt(value,n-2)==61 {2} else {1}} else {0};
    return repeat_until(n-pad,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>assets.char64(bytes.byteAt(value,i))<64);
}
fn recordError(row:j.Member,known:List<String>)->String {
    let name=row.key;
    let resolved=paths.resolvePath("",name);
    let issue=resolved.fold(fn(s)=>"",fn(e)=>e);
    if issue!="" {return issue;}
    let encoding=d.text(row.value,"encoding");
    let data=d.get(row.value,"data");
    if resolved!=Ok(name) || (encoding!="utf8" && encoding!="base64") ||
        (!refs.string(data) && !(encoding=="utf8" && x.jsonName(name) && (d.object(data) || refs.array(data)))) {
        return string_concat("Invalid project file record: ",name);
    }
    if encoding=="base64" && !base64(d.text(row.value,"data")) {return string_concat("Invalid base64 project file: ",name);}
    let path=lower(name);
    if refs.slot(known,path)<length(known) || !digest(d.text(row.value,"sha256")) {
        return string_concat("Invalid story file path or digest: ",name);
    }
    return "";
}
fn subset(row:j.Json,keys:List<String>)->j.Json {return j.object(keys.map(fn(key)=>d.member(key,d.get(row,key))));}
fn table(files:j.Json)->Result<j.Json,String> {
    var output:Buffer<j.Member>=Buffer.empty();
    var known:List<String>=[];
    var error:String="";
    for row in d.fields(files) {
        if error=="" {
            error=recordError(row,known);
            known=known.concat([lower(row.key)]);
            output=output.push(d.member(row.key,subset(row.value,["encoding","data","sha256"])));
        }
    }
    if error!="" {return Err(error);}
    return Ok(j.object(output.freeze()));
}
fn metadata(raw:j.Json,table:j.Json)->Result<j.Json,String> {
    let project=d.get(raw,"project");
    let toolkit=subset(d.get(raw,"toolkit"),["version","sourceHash"]);
    let entry=d.text(raw,"entry");
    let authored=d.get(d.get(table,entry),"data");
    if !d.object(authored) {return Err("Expected a project scene or asset JSON object");}
    let kind=p.storyKind(d.text(authored,"format"));
    if kind=="" {return Err("Story project needs a story pack or run entry");}
    if d.number(d.get(authored,"version"))!=1f64 || d.text(authored,"id")!=d.text(project,"id") ||
        d.number(d.get(project,"revision"))!=x.revision(authored) {
        return Err(string_concat("Version 4 project bundles need a matching ",string_concat(kind," entry")));
    }
    let info=d.overlay(subset(project,["id","revision"]),[x.label("entry",entry),x.label("kind",kind),d.member("toolkit",toolkit)]);
    return Ok(info);
}
pub fn open(raw:j.Json)->Result<Project,String> {
    let problem=headers(raw);
    if problem!="" {return Err(problem);}
    let files=table(d.get(raw,"files"))?;
    if length(d.fields(d.get(raw,"attachments")))>0 || length(d.fields(d.get(raw,"atlases")))>0 {
        return Err("This editor needs a story project without external attachments or decoded atlases");
    }
    let info=metadata(raw,files)?;
    let story=x.open(d.text(info,"entry"),files)?;
    let snapshot=d.overlay(subset(raw,["format","version","project"]),[d.member("toolkit",d.get(info,"toolkit")),
        d.member("entry",d.get(info,"entry")),d.member("files",files),d.member("attachments",j.object([]))]);
    return Ok(Project{metadata:info,snapshot:snapshot,story:story});
}
fn block(value:String,i:u32,output:Buffer<u32>)->Buffer<u32> {
    let a=assets.char64(bytes.byteAt(value,i));
    let b=assets.char64(bytes.byteAt(value,i+1));
    let c=assets.char64(bytes.byteAt(value,i+2));
    let last=assets.char64(bytes.byteAt(value,i+3));
    let first=output.push(4*a+quot_or(b,16,0));
    if c==64 {return first;}
    let second=first.push(16*rem_or(b,16,0)+quot_or(c,4,0));
    return if last==64 {second} else {second.push(64*rem_or(c,4,0)+last)};
}
fn decode(value:String)->List<u32> {
    let empty:Buffer<u32>=Buffer.empty();
    let output=repeat_until(quot_or(string_byte_len(value),4,0),empty,fn(buf)=>false,fn(i)=>fn(buf)=>block(value,i*4,buf));
    return output.freeze();
}
pub fn readFile(project:Project,path:String)->Result<List<u32>,String> {
    let name=paths.resolvePath("",path)?;
    let row=x.file(d.get(project.snapshot,"files"),name)?;
    if !refs.string(d.get(row,"data")) {return Err("Structured project file needs a host JSON encoder");}
    let value=d.text(row,"data");
    return Ok(if d.text(row,"encoding")=="base64" {decode(value)} else {refs.bytes(value)});
}
record Resource {source:j.Json,bytes:List<u32>,}
pub fn storyResource(project:Project,category:String,name:String)->Result<Resource,String> {
    let row=d.get(d.get(project.story.resources,category),name);
    if row==j.null() {return Err(string_concat("Unknown story resource ",string_concat(category,string_concat("/",name))));}
    let data=readFile(project,d.text(row,"path"))?;
    return Ok(Resource{source:row,bytes:data});
}

// Keep snapshots in the existing authoring document so restores, undo and
// redo see one atomic edit even when both recipe and template change.
pub fn reopen(editor:d.Editor)->Result<Project,String> {return open(d.get(editor.current,"storyProject"));}
fn store(editor:d.Editor,project:Project,label:String)->Result<d.Editor,String> {
    let draft=if editor.label=="" {d.begin(editor,label)} else {editor};
    let patch=d.Patch{metadata:[d.member("storyProject",project.snapshot)],upserts:[],removed:[]};
    let next=d.stage(draft,patch);
    let saved=if editor.label=="" {d.commit(next)} else {next};
    if saved.error!="" {return Err(saved.error);}
    return Ok(saved);
}
pub fn install(editor:d.Editor,raw:j.Json)->Result<d.Editor,String> {
    let project=open(raw)?;
    return store(editor,project,"Open story project");
}
pub fn exportProject(editor:d.Editor)->Result<j.Json,String> {
    let project=reopen(editor)?;
    return Ok(project.snapshot);
}
record Edit {id:String,expect:f64,revision:f64,files:List<j.Member>,}
fn amended(before:j.Json,edit:Edit)->Result<j.Json,String> {
    let meta=d.get(before,"project");
    if d.text(meta,"id")!=edit.id || d.number(d.get(meta,"revision"))!=edit.expect || !d.object(d.get(before,"files")) {return Err("Stale story project edit");}
    let names=edit.files.map(fn(row)=>row.key);
    if length(names.filter(fn(name)=>length(names.filter(fn(other)=>other==name))>1))>0 {return Err("Duplicate project file edit");}
    if !rev.revision(edit.revision) {return Err("Invalid project revision");}
    let header=d.overlay(meta,[d.member("revision",j.number(d.token(edit.revision)))]);
    let files=d.overlay(d.get(before,"files"),edit.files);
    return Ok(d.overlay(before,[d.member("project",header),d.member("files",files)]));
}
pub fn revise(editor:d.Editor,edit:Edit)->Result<d.Editor,String> {
    let updated=amended(d.get(editor.current,"storyProject"),edit)?;
    let project=open(updated)?;
    return store(editor,project,"Edit story project");
}

record Inventory {metadata:j.Json,files:List<String>,templates:List<j.Json>,resources:j.Json,}
pub fn inventory(project:Project)->Inventory {
    return Inventory{metadata:project.metadata,files:props.keys(d.get(project.snapshot,"files")),
        templates:x.storyTemplates(project.story),resources:project.story.resources};
}

// Preserve the owner's relative reference and the existing file position.
// The host supplies digests for the two newly encoded documents. No other
// record should change when editing one template.
record TemplateEdit {name:String,expect:f64,revision:f64,patch:j.Json,projectRevision:f64,templateHash:String,manifestHash:String,}
fn updatedFile(table:j.Json,name:String,data:j.Json,sha:String)->j.Member {
    let row=d.overlay(d.get(table,name),[d.member("data",data),x.label("sha256",sha)]);
    return d.member(name,row);
}
fn revisionValue(n:f64)->j.Member {return d.member("revision",j.number(d.token(n)));}
fn changedTemplate(before:j.Json,change:TemplateEdit)->Result<j.Json,String> {
    if d.number(d.get(before,"revision"))!=change.expect {return Err("Stale story template edit");}
    if !rev.revision(change.revision) || !rev.revision(change.projectRevision) {return Err("Invalid project revision");}
    if !digest(change.templateHash) || !digest(change.manifestHash) {return Err("Supply the updated template and recipe digests");}
    if !d.object(change.patch) || length(["format","version","id","revision"].filter(fn(key)=>d.has(change.patch,key)))>0 {
        return Err("Template patch cannot replace identity fields");
    }
    let changed=edits.merge(before,change.patch)?;
    return Ok(d.overlay(changed,[revisionValue(change.revision)]));
}
pub fn planTemplate(project:Project,change:TemplateEdit)->Result<Edit,String> {
    let recipe=project.story.manifest;
    let entry=d.text(project.metadata,"entry");
    let before=x.storyTemplate(project.story,change.name)?;
    let updated=changedTemplate(before,change)?;
    let path=paths.resolvePath(entry,d.text(d.get(recipe,"templates"),change.name))?;
    let manifest=d.overlay(recipe,[revisionValue(change.projectRevision)]);
    let table=d.get(project.snapshot,"files");
    let templateFile=updatedFile(table,path,updated,change.templateHash);
    let header=updatedFile(table,entry,manifest,change.manifestHash);
    return Ok(Edit{id:d.text(recipe,"id"),expect:x.revision(recipe),revision:change.projectRevision,files:[templateFile,header]});
}
