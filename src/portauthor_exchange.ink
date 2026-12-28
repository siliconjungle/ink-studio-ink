module StudioAuthorExchange;
import "portauthor_packs.ink" as packs;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_selection.ink" as trim;
import "portauthor_paths.ink" as p;
import "portauthor_references.ink" as refs;
import "portauthor_properties.ink" as props;
import "portauthor_portable.ink" as paths;
import "portauthor_revisions.ink" as rev;

// Recipe validation is deliberately independent of project mounting.
// Relative paths are checked against the owner's directory only on open.
pub fn kindOf(format:String)->Option<String> {
    let kind=p.storyKind(format);
    return if kind=="" {None} else {Some(kind)};
}
fn jsonName(name:String)->Bool {
    let n=string_byte_len(name);
    if n<5 {return false;}
    let suffix=repeat_until(5,"",fn(s)=>false,fn(i)=>fn(s)=>string_concat(s,refs.lower(name,n-5+i)));
    return suffix==".json";
}
fn path(value:j.Json,json:Bool)->Bool {
    let name=j.as_text(value).fold(fn(s)=>s,fn(e)=>"");
    let n=string_byte_len(name);
    if n==0 || n>12288 {return false;}
    let b=repeat_until(n,trim.Bounds{first:0,end:0,units:0},fn(q)=>q.units>4096,fn(i)=>fn(q)=>trim.scan(name,i,q));
    return p.storyPath(b.units,b.end!=0,json,if jsonName(name) {".json"} else {""});
}
fn validSection(value:j.Json,kind:String)->Bool {
    if !d.object(value) || !p.storySection(props.keys(value)) {return false;}
    if kind=="assets" {return length(d.fields(value).filter(fn(row)=>!refs.validRef(row.value)))==0;}
    return length(d.fields(value).filter(fn(row)=>!path(row.value,kind=="templates")))==0;
}
fn fileList(row:j.Json,key:String)->List<j.Json> {return refs.items(d.get(row,key));}
fn files(row:j.Json,key:String)->Bool {
    if !d.has(row,key) {return true;}
    let entries=fileList(row,key);
    if !refs.array(d.get(row,key)) || !p.storyFileCount(length(entries),key=="assetPacks") {return false;}
    let unique=entries.filter(fn(v)=>length(entries.filter(fn(other)=>v==other))==1);
    return p.storyFiles(length(entries),length(unique),entries.map(fn(v)=>path(v,true)));
}
fn packError(row:j.Json)->String {
    if !files(row,"documents") {return "Story pack needs up to 32 distinct story document files";}
    let templates=props.mapAt(row,"templates");
    if !validSection(templates,"templates") {return "Invalid story exchange templates";}
    if !p.storySources(length(fileList(row,"documents")),length(d.fields(templates))) {return "Story pack needs story documents or templates";}
    let assets=props.mapAt(row,"assets");
    if !validSection(assets,"assets") {return "Invalid story exchange pinned assets";}
    if !p.storyRegistry(length(d.fields(assets)),d.has(row,"assetRegistry"),path(d.get(row,"assetRegistry"),true),files(row,"assetPacks")) {
        return "Story pack assets need a locked registry or distinct native asset-pack files";
    }
    return "";
}
fn runError(row:j.Json)->String {
    if !p.storyRun(path(d.get(row,"events"),true),d.has(row,"pack"),path(d.get(row,"pack"),true),
        d.has(row,"recording"),path(d.get(row,"recording"),true)) {
        return "Story run needs an event log and optional story pack and native recording files";
    }
    return "";
}
fn revision(row:j.Json)->f64 {
    let n=d.get(row,"revision");
    return if n==j.null() {1f64} else {d.number(n)};
}
pub fn validate(row:j.Json)->Result<j.Json,String> {
    let kind=p.storyKind(d.text(row,"format"));
    if !p.storyHeader(kind,props.keys(row),d.number(d.get(row,"version")),d.text(row,"id"),revision(row)) {
        return Err("Expected a version 1 story pack or run recipe with an ID and positive revision");
    }
    if !validSection(props.mapAt(row,"inputs"),"inputs") {return Err("Invalid story exchange inputs");}
    if !validSection(props.mapAt(row,"media"),"media") {return Err("Invalid story exchange media");}
    let error=if kind=="story-pack" {packError(row)} else {runError(row)};
    if error!="" {return Err(error);}
    return Ok(row);
}

// Files arrive from the host with structured JSON already decoded in data.
// Opaque media stays in its original encoding. The registry path, not the
// project entry, owns each asset filename.
record Story {nativePacks:List<j.Json>,manifest:j.Json,templates:j.Json,resources:j.Json,registryFile:String,registry:refs.Registry,}
fn label(key:String,value:String)->j.Member {return d.member(key,j.text(value));}
fn file(table:j.Json,name:String)->Result<j.Json,String> {
    if !d.has(table,name) {return Err(string_concat("Missing project file: ",name));}
    return Ok(d.get(table,name));
}
fn template(table:j.Json,entry:String,row:j.Member)->Result<j.Json,String> {
    let name=paths.resolvePath(entry,j.as_text(row.value).fold(fn(s)=>s,fn(e)=>""))?;
    let found=file(table,name)?;
    let data=d.get(found,"data");
    if d.text(data,"format")!="ink-studio/story-template" || d.number(d.get(data,"version"))!=1f64 ||
        !p.storyName(d.text(data,"id")) || !rev.revision(d.number(d.get(data,"revision"))) {
        return Err(string_concat("Invalid story template ",row.key));
    }
    return Ok(data);
}
fn resource(table:j.Json,entry:String,row:j.Member)->Result<j.Json,String> {
    let name=paths.resolvePath(entry,j.as_text(row.value).fold(fn(s)=>s,fn(e)=>""))?;
    let found=file(table,name)?;
    return Ok(j.object([label("path",name),d.member("sha256",d.get(found,"sha256"))]));
}
pub fn resolveStoryAsset(table:j.Json,story:Story,reference:j.Json,kind:Option<List<String>>)->Result<j.Json,String> {
    if story.registryFile=="" {return Err("Story bundle has no asset registry");}
    let bound=refs.bind(story.registry,reference,kind);
    if bound.error!="" {return Err(bound.error);}
    let name=paths.resolvePath(story.registryFile,d.text(bound.snapshot,"file"))?;
    let found=file(table,name)?;
    if d.get(found,"sha256")!=d.get(bound.snapshot,"sha256") {
        return Err(string_concat("Pinned story asset SHA-256 mismatch for ",refs.key(reference)));
    }
    return Ok(d.overlay(bound.snapshot,[label("path",name)]));
}
fn collect(table:j.Json,entry:String,story:Story,key:String)->Result<j.Json,String> {
    var rows:Buffer<j.Member>=Buffer.empty();
    var error:String="";
    for row in d.fields(d.get(story.manifest,key)) {
        if error=="" {
            let result=if key=="templates" {template(table,entry,row)} else {
                if key=="assets" {resolveStoryAsset(table,story,row.value,None)} else {resource(table,entry,row)}
            };
            error=result.fold(fn(v)=>"",fn(e)=>e);
            rows=rows.push(d.member(row.key,result.fold(fn(v)=>v,fn(e)=>j.null())));
        }
    }
    if error!="" {return Err(error);}
    return Ok(j.object(rows.freeze()));
}
fn registry(table:j.Json,entry:String,story:Story)->Result<Story,String> {
    if !d.has(story.manifest,"assetRegistry") {return Ok(story);}
    let path=paths.resolvePath(entry,d.text(story.manifest,"assetRegistry"));
    let issue=path.fold(fn(v)=>"",fn(e)=>e);
    if issue!="" {return Err(issue);}
    let name=path.fold(fn(v)=>v,fn(e)=>"");
    if !d.has(table,name) {return Err(string_concat("Missing project file: ",name));}
    let compiled=refs.compile(d.get(d.get(table,name),"data"),false);
    if compiled.error!="" {return Err(compiled.error);}
    return Ok(Story{..story,registryFile:name,registry:compiled});
}
fn packSource(table:j.Json,entry:String,ref:j.Json)->d.View {
    let path=paths.resolvePath(entry,j.as_text(ref).fold(fn(s)=>s,fn(e)=>""));
    let issue=path.fold(fn(v)=>"",fn(e)=>e);
    if issue!="" {return d.View{snapshot:j.null(),error:issue};}
    let name=path.fold(fn(v)=>v,fn(e)=>"");
    if !d.has(table,name) {return d.View{snapshot:j.null(),error:string_concat("Missing project file: ",name)};}
    return d.View{snapshot:d.get(d.get(table,name),"data"),error:""};
}
fn readPacks(table:j.Json,entry:String,story:Story)->Result<Story,String> {
    let sources=fileList(story.manifest,"assetPacks").map(fn(ref)=>packSource(table,entry,ref));
    var installed:List<j.Json>=[];
    var problem:String="";
    for source in sources {
        if problem=="" {
            let merged=if source.error=="" {packs.mergeNormalized(installed,source.snapshot)} else {packs.report([],source.error)};
            problem=merged.error;
            installed=merged.packs;
        }
    }
    if problem!="" {return Err(problem);}
    return registry(table,entry,Story{..story,nativePacks:installed});
}
pub fn storyAssetPacks(story:Story)->List<j.Json> {return story.nativePacks;}
fn mount(table:j.Json,entry:String,story:Story)->Result<Story,String> {
    let sources=collect(table,entry,story,"templates");
    let error=sources.fold(fn(value)=>"",fn(e)=>e);
    if error!="" {return Err(error);}
    let result=if d.has(story.manifest,"assetPacks") {readPacks(table,entry,story)} else {registry(table,entry,story)};
    let issue=result.fold(fn(value)=>"",fn(e)=>e);
    if issue!="" {return Err(issue);}
    let locked=result.fold(fn(v)=>v,fn(e)=>story);
    let templates=sources.fold(fn(v)=>v,fn(e)=>j.null());
    let assets=collect(table,entry,locked,"assets")?;
    let inputs=collect(table,entry,locked,"inputs")?;
    let media=collect(table,entry,locked,"media")?;
    let resources=j.object([d.member("assets",assets),d.member("inputs",inputs),d.member("media",media)]);
    return Ok(Story{..locked,templates:templates,resources:resources});
}
pub fn open(entry:String,table:j.Json)->Result<Story,String> {
    if !d.has(table,entry) {return Err(string_concat("Missing project file: ",entry));}
    let row=d.get(d.get(table,entry),"data");
    let issue=validate(row).fold(fn(value)=>"",fn(e)=>e);
    if issue!="" {return Err(issue);}
    if p.storyKind(d.text(row,"format"))!="story-pack" || length(fileList(row,"documents"))!=0 {
        return Err("This editor supports template packs without story documents");
    }
    let empty=Story{nativePacks:[],manifest:row,templates:j.object([]),resources:j.object([]),registryFile:"",registry:refs.Registry{entries:[],error:""}};
    return mount(table,entry,empty);
}
pub fn storyTemplate(story:Story,name:String)->Result<j.Json,String> {
    if !d.has(story.templates,name) {return Err(string_concat("Unknown story template ",name));}
    return Ok(d.get(story.templates,name));
}
pub fn storyTemplates(story:Story)->List<j.Json> {
    return d.fields(story.templates).map(fn(row)=>j.object([label("name",row.key),d.member("id",d.get(row.value,"id")),
        d.member("revision",d.get(row.value,"revision"))]));
}
