module Studio.AuthorArchive;
import "../src/portauthor_mutations.ink" as edits;
import "../src/portauthor_archive.ink" as a;
import "std:json" as j;
import "../src/portauthor_exchange.ink" as x;
import "../src/portauthor_document.ink" as d;
// Node probe from Studio. Structured file data in the Ink test is decoded
// at the host boundary. As with open() without a digest callback, the
// checksum fixtures exercise the registry lock, not hash computation.
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const src=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/'+n+'.js'],{encoding:'utf8'});
// const A=Function('const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),src('story-document'),src('story-inventory'),...['p00-procedural','p23-authoring-document','p23z-asset-references','p23zz-story-exchange','p24-project-bundles'].map(read)].join('\n')+'\nreturn KIT.authoring')();
// const S=A.storyExchange,B=A.projectBundles;
// const sha='a'.repeat(64),other='b'.repeat(64),entry='rooms/start.json';
// const ref={asset:'town/Bell',revision:3};
// const registry={format:'ink-studio/asset-registry',version:1,entries:[{...ref,kind:'sound',file:'../media/bell.wav',sha256:sha}]};
// const pack={format:S.packFormat,version:1,id:'hall',revision:4,templates:{gate:'./gate.JSON'},inputs:{plan:'../map.txt'},assetRegistry:'locks/list.json',assets:{bell:ref}};
// const template={format:'ink-studio/story-template',version:1,id:'door',revision:2,caption:'North'};
// const file=v=>({encoding:'utf8',data:typeof v==='string'?v:JSON.stringify(v),sha256:sha});
// const files={[entry]:file(pack),'rooms/gate.JSON':file(template),'map.txt':file('slate'),'rooms/locks/list.json':file(registry),'rooms/media/bell.wav':file('chime')};
// const bundle={format:B.format,version:4,project:{id:'hall',revision:4},entry,toolkit:{version:'1',sourceHash:sha},files};
// const open=(extra={},headers={})=>B.open({...bundle,...headers,files:{...files,...extra}});
// const opened=open();console.log(opened.metadata,opened.storyTemplates(),opened.storyResources(),opened.snapshot().attachments);
// for(const f of [
// ()=>S.validate({...pack,documents:['a.json','a.json']}),()=>S.validate({...pack,assetRegistry:undefined}),
// ()=>S.validate({...pack,inputs:{constructor:'a'}}),()=>S.validate({format:S.runFormat,id:'run',version:1,events:'run.txt'}),
// ()=>open({'rooms/media/bell.wav':{...files['rooms/media/bell.wav'],sha256:other}}),
// ()=>open({[entry]:file({...pack,assets:{bell:{...ref,revision:8}}})}),
// ()=>open({[entry]:file({...pack,inputs:{plan:'../../outside'}})}),
// ()=>open({[entry]:file({...pack,templates:{gate:'absent.json'}})}),
// ()=>open({'MAP.TXT':file('duplicate')}),()=>open({}, {project:{id:'hall',revision:5}}),
// ()=>open({'rooms/gate.JSON':file({...template,revision:0})}),
// ()=>open({'./wrong':file('x')}),()=>opened.storyTemplate('other')
// ])try{f()}catch(e){console.log(e.message)}
// const revised=open({'rooms/gate.JSON':file({...template,revision:3,caption:'East'}),[entry]:file({...pack,revision:5})},{project:{id:'hall',revision:5}});
// console.log(B.open(revised.snapshot()).storyTemplate('gate'),S.kindOf(S.runFormat));
fn str(k:String,s:String)->j.Member {return d.member(k,j.text(s));}
fn num(k:String,n:String)->j.Member {return d.member(k,j.number(n));}
fn field(k:String,v:j.Json)->j.Json {return j.object([d.member(k,v)]);}
fn put(row:j.Json,k:String,v:j.Json)->j.Json {return d.overlay(row,[d.member(k,v)]);}
fn sha()->String {return "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";}
fn reference()->j.Json {return j.object([str("asset","town/Bell"),num("revision","3")]);}
fn pack()->j.Json {
    return j.object([str("format","ink-studio/story-pack"),num("version","1"),str("id","hall"),num("revision","4"),
        d.member("templates",field("gate",j.text("./gate.JSON"))),d.member("inputs",field("plan",j.text("../map.txt"))),
        str("assetRegistry","locks/list.json"),d.member("assets",field("bell",reference()))]);
}
fn test_recipe()->Bool {
    let run=j.object([str("format","ink-studio/story-run"),str("id","run"),num("version","1"),str("events","run.txt")]);
    return x.kindOf("ink-studio/story-run")==Some("story-run") && x.kindOf("ink-studio/story-pack")==Some("story-pack") &&
        x.kindOf("unknown")==None && x.validate(pack())==Ok(pack()) &&
        x.validate(run)==Err("Story run needs an event log and optional story pack and native recording files") &&
        x.validate(put(pack(),"inputs",field("constructor",j.text("a"))))==Err("Invalid story exchange inputs") &&
        x.validate(put(pack(),"documents",j.array([j.text("a.json"),j.text("a.json")])))==Err("Story pack needs up to 32 distinct story document files");
}
fn template(rev:String,caption:String)->j.Json {
    return j.object([str("format","ink-studio/story-template"),num("version","1"),str("id","door"),num("revision",rev),str("caption",caption)]);
}
fn registry()->j.Json {
    let row=d.overlay(reference(),[str("kind","sound"),str("file","../media/bell.wav"),str("sha256",sha())]);
    return j.object([str("format","ink-studio/asset-registry"),num("version","1"),d.member("entries",j.array([row]))]);
}
fn file(data:j.Json)->j.Json {return j.object([str("encoding","utf8"),d.member("data",data),str("sha256",sha())]);}
fn files()->j.Json {
    return j.object([d.member("rooms/start.json",file(pack())),d.member("rooms/gate.JSON",file(template("2","North"))),
        d.member("map.txt",file(j.text("slate"))),d.member("rooms/locks/list.json",file(registry())),d.member("rooms/media/bell.wav",file(j.text("chime")))]);
}
fn archive(rows:j.Json)->j.Json {
    let toolkit=j.object([str("version","1"),str("sourceHash",sha())]);
    let project=j.object([str("id","hall"),num("revision","4")]);
    return j.object([str("format","ink-studio/project-bundle"),num("version","4"),d.member("project",project),d.member("toolkit",toolkit),
        str("entry","rooms/start.json"),d.member("files",rows)]);
}
fn resources(project:a.Project)->Bool {
    let resources=project.story.resources;
    let bell=d.get(d.get(resources,"assets"),"bell");
    let plan=d.get(d.get(resources,"inputs"),"plan");
    return d.text(bell,"path")=="rooms/media/bell.wav" && d.text(plan,"path")=="map.txt" &&
        d.text(project.metadata,"kind")=="story-pack" && a.storyResource(project,"assets","bell")==Ok(a.Resource{source:bell,bytes:[99,104,105,109,101]}) &&
        a.storyResource(project,"inputs","plan")==Ok(a.Resource{source:plan,bytes:[115,108,97,116,101]}) && a.readFile(project,"./other")==Err("Missing project file: other") &&
        x.storyTemplates(project.story)==[j.object([str("name","gate"),str("id","door"),num("revision","2")])] &&
        x.storyTemplate(project.story,"other")==Err("Unknown story template other") &&
        project.snapshot==put(archive(files()),"attachments",j.object([]));
}
fn test_project()->Bool {return a.open(archive(files())).fold(fn(p)=>resources(p),fn(e)=>false);}
fn checkFile(path:String,value:j.Json)->String {
    return a.open(archive(put(files(),path,value))).fold(fn(p)=>"",fn(e)=>e);
}
fn checkRecipe(value:j.Json)->String {return checkFile("rooms/start.json",file(value));}
fn test_invalid_references()->Bool {
    let ref=put(reference(),"revision",j.number("8"));
    let missing=put(pack(),"templates",field("gate",j.text("absent.json")));
    let outside=put(pack(),"inputs",field("plan",j.text("../../outside")));
    let mismatched=put(file(j.text("chime")),"sha256",j.text("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"));
    return checkRecipe(put(pack(),"assets",field("bell",ref)))=="Unknown asset revision town/Bell@8" &&
        checkRecipe(missing)=="Missing project file: rooms/absent.json" &&
        checkRecipe(outside)=="Project reference leaves the root: ../../outside" &&
        checkFile("rooms/media/bell.wav",mismatched)=="Pinned story asset SHA-256 mismatch for town/Bell@3";
}
fn test_invalid_files()->Bool {
    let wrong=put(archive(files()),"project",j.object([str("id","hall"),num("revision","5")]));
    return checkFile("rooms/gate.JSON",file(template("0","North")))=="Invalid story template gate" &&
        checkFile("MAP.TXT",file(j.text("duplicate")))=="Invalid story file path or digest: MAP.TXT" &&
        checkFile("./wrong",file(j.text("x")))=="Invalid project file record: ./wrong" &&
        a.open(wrong)==Err("Version 4 project bundles need a matching story-pack entry");
}
fn test_missing_registry()->Bool {
    let unlocked=j.object(d.fields(pack()).filter(fn(row)=>row.key!="assetRegistry"));
    let expected="Story pack assets need a locked registry or distinct native asset-pack files";
    return x.validate(unlocked)==Err(expected) && x.open("rooms/start.json",put(files(),"rooms/start.json",file(unlocked)))==Err(expected);
}
fn changes()->a.Edit {
    let recipe=put(pack(),"revision",j.number("5"));
    return a.Edit{id:"hall",expect:4f64,revision:5f64,files:[d.member("rooms/gate.JSON",file(template("3","East"))),
        d.member("rooms/start.json",file(recipe))]};
}
fn edited()->Result<d.Editor,String> {
    let before=a.install(d.empty(3),archive(files()))?;
    return a.revise(before,changes());
}
fn restored()->Result<d.Editor,String> {
    let saved=edited()?;
    return Ok(d.restoreSession(d.empty(3),d.exportSession(saved)));
}
fn roundtrip()->Result<Bool,String> {
    let copy=restored()?;
    let exported=a.exportProject(copy)?;
    let reopened=a.open(exported)?;
    return Ok(copy.error=="" && copy.revision==2f64 && d.get(reopened.metadata,"revision")==j.number("5") &&
        x.storyTemplate(reopened.story,"gate")==Ok(template("3","East")) &&
        d.get(d.get(exported,"files"),"rooms/locks/list.json")==file(registry()));
}
fn transaction()->Result<Bool,String> {
    let copy=restored()?;
    let previous=d.undo(copy);
    let stale=a.revise(copy,changes());
    let invalid=a.Edit{..changes(),files:[d.member("rooms/gate.JSON",file(template("3","East")))]};
    let rejected=a.revise(previous,invalid);
    return Ok(d.get(previous.current,"storyProject")==put(archive(files()),"attachments",j.object([])) &&
        d.redo(previous).current==copy.current && stale==Err("Stale story project edit") &&
        rejected==Err("Version 4 project bundles need a matching story-pack entry"));
}
fn test_revision_roundtrip()->Bool {return roundtrip().fold(fn(v)=>v,fn(e)=>false);}
fn test_transaction()->Bool {return transaction().fold(fn(v)=>v,fn(e)=>false);}
// const run={format:S.runFormat,version:1,id:'r',events:'./Run.JSON',revision:null};
// for(const recipe of [run,{...pack,revision:undefined},{...pack,id:'constructor'},{...pack,assets:{bell:{asset:'bell',revision:0}}},{...pack,templates:{}},{...pack,media:{a:'  '}},{...pack,inputs:{a:'x'.repeat(4097)}}])try{console.log(S.validate(recipe)===recipe)}catch(e){console.log(e.message)}
// try{open({'map.txt':{...file('x*=='),encoding:'base64'}})}catch(e){console.log(e.message)}
// console.log(opened.storyResource('assets','bell').path,opened.readFile('./map.txt'));
// const portable=open({'rooms/media/bell.wav':{...file('Y2hpbWU='),encoding:'base64'}});
// console.log([...portable.storyResource('assets','bell').bytes]);
fn test_recipe_defaults()->Bool {
    let run=j.object([str("format","ink-studio/story-run"),num("version","1"),str("id","r"),str("events","./Run.JSON"),d.member("revision",j.null())]);
    let simple=j.object(d.fields(pack()).filter(fn(row)=>row.key!="revision"));
    let bad=put(pack(),"assets",field("bell",j.object([str("asset","bell"),num("revision","0")])));
    return x.validate(run)==Ok(run) && x.validate(simple)==Ok(simple) &&
        x.validate(put(pack(),"id",j.text("constructor")))==Err("Expected a version 1 story pack or run recipe with an ID and positive revision") &&
        x.validate(bad)==Err("Invalid story exchange pinned assets") && x.validate(put(pack(),"templates",j.object([])))==Err("Story pack needs story documents or templates") &&
        x.validate(put(pack(),"media",field("a",j.text("  "))))==Err("Invalid story exchange media");
}
fn test_binary_resource()->Bool {
    let encoded=put(file(j.text("Y2hpbWU=")),"encoding",j.text("base64"));
    let data=put(files(),"rooms/media/bell.wav",encoded);
    let loaded=a.open(archive(data));
    return loaded.fold(fn(p)=>a.readFile(p,"rooms/media/bell.wav")==Ok([99,104,105,109,101]),fn(e)=>false) &&
        checkFile("map.txt",put(encoded,"data",j.text("x*==")))=="Invalid base64 project file: map.txt";
}
// After the pinned bundle setup above
// const digest=v=>require('crypto').createHash('sha256').update(JSON.stringify(v)).digest('hex');
// const gate={...template,revision:3,caption:'East'},header={...pack,revision:5};
// const changed=open({'rooms/gate.JSON':{...file(gate),sha256:digest(gate)},[entry]:{...file(header),sha256:digest(header)}},{project:{id:'hall',revision:5}});
// console.log(changed.files(),changed.storyTemplates(),changed.storyResources().assets.bell.path,digest(gate),digest(header));
// console.log(B.open(changed.snapshot()).storyTemplate('gate'));
fn patchTemplate()->a.TemplateEdit {
    return a.TemplateEdit{name:"gate",expect:2f64,revision:3f64,projectRevision:5f64,patch:field("caption",j.text("East")),
        templateHash:"79511099f43887a006f503f4ff44f8e0581012a3b1616c0a3738aae44fd6f70d",
        manifestHash:"d6f0b9bd5a4f23d8d2ffdce370c2909175fe2df83eb4727eb3611055b69abfe7"};
}
fn planned(project:a.Project)->Bool {
    let change=patchTemplate();
    let stale=a.TemplateEdit{..change,expect:1f64};
    let wrong=a.TemplateEdit{..change,patch:field("id",j.text("new"))};
    return a.planTemplate(project,stale)==Err("Stale story template edit") &&
        a.planTemplate(project,wrong)==Err("Template patch cannot replace identity fields") &&
        a.planTemplate(project,a.TemplateEdit{..change,name:"other"})==Err("Unknown story template other");
}
fn test_template_errors()->Bool {return a.open(archive(files())).fold(fn(p)=>planned(p),fn(e)=>false);}
fn verifyInventory(project:a.Project)->Bool {
    let info=a.inventory(project);
    let names=["rooms/start.json","rooms/gate.JSON","map.txt","rooms/locks/list.json","rooms/media/bell.wav"];
    let table=d.get(project.snapshot,"files");
    return info.files==names && info.templates==[j.object([str("name","gate"),str("id","door"),num("revision","3")])] &&
        d.text(d.get(d.get(info.resources,"assets"),"bell"),"path")=="rooms/media/bell.wav" &&
        d.get(info.metadata,"revision")==j.number("5") && x.storyTemplate(project.story,"gate")==Ok(template("3","East")) &&
        d.text(d.get(table,"rooms/gate.JSON"),"sha256")==patchTemplate().templateHash &&
        d.text(d.get(table,"rooms/start.json"),"sha256")==patchTemplate().manifestHash;
}
fn grouped()->Result<Bool,String> {
    let base=a.install(d.empty(3),archive(files()))?;
    let project=a.reopen(base)?;
    let plan=a.planTemplate(project,patchTemplate())?;
    let draft=edits.setEnvironment(d.begin(base,"Edit room and gate"),field("arrival",j.text("East")));
    let staged=a.revise(draft,plan)?;
    let changed=d.commit(staged);
    let next=a.reopen(changed)?;
    return Ok(verifyInventory(next) && changed.revision==2f64 && d.undo(changed).current==base.current &&
        d.text(d.get(changed.current,"environment"),"arrival")=="East" && d.redo(d.undo(changed)).current==changed.current);
}
fn test_grouped_edit()->Bool {return grouped().fold(fn(v)=>v,fn(e)=>false);}

// Pinned project loader probe. Start with the loader in author_packs
// through const P. Add src('story-document') and src('story-inventory')
// after src('look-inputs') and append p23z-asset-references,
// p23zz-story-exchange and p24-project-bundles to its kit module list.
// Then use the archive fixture above from const S through const open.
// const art=revision=>({format:'ink-studio/asset-pack',version:1,id:'art',title:'Art',revision,environmentImages:[{id:'art/sky',width:1,height:1,pixels:[0,1,2,255]}]});
// const recipe=file({...pack,assetPacks:['../art.json','update.json']});
// const mount=last=>open({[entry]:recipe,'art.json':file(art(2)),'rooms/update.json':file(last)}).storyAssetPacks();
// console.log(mount(art(3)),mount(art(1)));
// console.log(mount({format:'ink-studio/asset-bundle',version:1,packs:[art(3)]})[0].revision);
// for(const last of [{...art(2),title:'new'},{...art(2),environmentImages:[]}])try{mount(last)}catch(e){console.log(e.message)}
fn artwork(rev:String)->j.Json {
    let image=j.object([str("id","art/sky"),num("width","1"),num("height","1"),
        d.member("pixels",j.array(["0","1","2","255"].map(fn(byte)=>j.number(byte))))]);
    return j.object([str("format","ink-studio/asset-pack"),num("version","1"),str("id","art"),str("title","Art"),
        num("revision",rev),d.member("environmentImages",j.array([image]))]);
}
fn mountPack(last:j.Json)->Result<a.Project,String> {
    let recipe=d.overlay(pack(),[d.member("assetPacks",j.array([j.text("../art.json"),j.text("update.json")]))]);
    let table=d.overlay(files(),[d.member("rooms/start.json",file(recipe)),d.member("art.json",file(artwork("2"))),d.member("rooms/update.json",file(last))]);
    return a.open(archive(table));
}
fn loaded(project:a.Project,revision:String)->Bool {
    let reopened=a.open(project.snapshot);
    let rows=x.storyAssetPacks(project.story);
    let normalized=d.overlay(artwork(revision),[d.member("families",j.array([])),d.member("replacements",j.object([]))]);
    let row=rows.at_or(0,j.null());
    return length(rows)==1 && d.get(row,"revision")==j.number(revision) && d.get(row,"environmentImages")==d.get(normalized,"environmentImages") &&
        d.get(row,"families")==j.array([]) && d.get(row,"replacements")==j.object([]) &&
        reopened.fold(fn(next)=>x.storyAssetPacks(next.story)==rows,fn(e)=>false);
}
fn test_native_packs()->Bool {
    let conflict=d.overlay(artwork("2"),[str("title","new")]);
    let empty=d.overlay(artwork("2"),[d.member("environmentImages",j.array([]))]);
    return mountPack(artwork("3")).fold(fn(v)=>loaded(v,"3"),fn(e)=>false) &&
        mountPack(artwork("1")).fold(fn(v)=>loaded(v,"2"),fn(e)=>false) &&
        mountPack(conflict).fold(fn(v)=>false,fn(e)=>e=="Conflicting content for art revision 2") &&
        mountPack(empty).fold(fn(v)=>false,fn(e)=>e=="An asset pack needs families, looks, materials, environments or environment images");
}
fn test_native_bundle()->Bool {
    let bundle=j.object([str("format","ink-studio/asset-bundle"),num("version","1"),d.member("packs",j.array([artwork("3")]))]);
    let project=mountPack(bundle);
    return project.fold(fn(v)=>loaded(v,"3"),fn(e)=>false);
}
