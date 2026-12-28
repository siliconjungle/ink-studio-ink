module Studio.AuthorPacks;
import "../src/portauthor_pack_edits.ink" as edit;
import "../src/portauthor_pack_catalog.ink" as cat;
import "../src/portauthor_packs.ink" as packs;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_families.ink" as f;
import "../src/portauthor_pack_media.ink" as media;
// Reproduce from Studio using node on stdin with the following JS.
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const src=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/'+n+'.js'],{encoding:'utf8'});
// const cache={};function lib(path){const id=path.replace(/^\.\//,'').replace(/\.js$/,''); if(!cache[id]){const m=cache[id]={exports:{}}; Function('require','module',src(id))(lib,m)}return cache[id].exports}
// const A=Function('RenderStages','PixelLook','SplatEffects','const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),src('look-inputs'),...['p00-procedural','p23-authoring-document','p69-material-masks','p89-asset-families','p90-asset-looks','p90-asset-materials','p94-environment-packs','p90-asset-packs'].map(read)].join('\n')+'\nreturn KIT.authoring')(lib('render-stages'),lib('pixel-look'),lib('splat-effects'));
// const P=A.assetPacks;
// const family=id=>({id:id+'/gate',kind:'gate',version:2,bounds:{min:[0,0,0],max:[1,2,1]},sockets:{lamp:{p:[0,1,0],dir:[0,1,0]}},requiredSockets:['lamp'],variants:[{id:'plain',recipe:{type:'oak'}},{id:'fancy',weight:3,recipe:{type:'glass'}}]});
// const pack=(id,from)=>({format:'ink-studio/asset-pack',version:1,id,revision:4,title:' '+id+' ',families:[family(id)],replacements:from?{[from+'/gate']:id+'/gate'}:{}});
// const base=pack('base'),night=pack('night','base'),snow=pack('snow','night'),packs=[snow,base,night];
// console.log(JSON.stringify(P.manifest(base)));
// const cat=P.create({packs}),active=cat.compile(['night','missing','snow']);
// console.log(active.missing,active.resolve('base/gate').id,active.choose('base/gate','west',99,'absent'),cat.owner('snow/gate'));
// console.log(P.bundle(packs,['snow']).packs.map(x=>x.id));
// const next=P.reviseFamily(base,'base/gate',{label:'Gate'});
// console.log(next.revision,next.families[0].version,P.merge(packs,next).updated,P.merge([next],base).keptNewer);
// for(const f of [()=>P.create({packs:[night]}),()=>P.merge(packs,{...base,title:'other'}),()=>P.bundle(packs,['missing']),()=>P.create({packs:[base,base]}),()=>P.manifest({...base,families:[family('base'),family('base')]}),()=>P.create({packs:[pack('base','night'),night]}).compile(['night','base'])])try{f()}catch(e){console.log(e.message)}
// const look=P.savePaletteLook({id:'sky/sunset',label:' Sunset ',palette:['#ff0000','#ffff00']});
// console.log(JSON.stringify(look),P.reviseLook(look,'sky/sunset',{label:'Dusk'}).revision);
// const env={format:base.format,version:1,id:'sky',title:'Sky',revision:1,environments:[{id:'sky/dusk',label:' Light ',settings:{look:{horizonBands:{bands:[{image:{asset:'art/sky',revision:2}}]}}}}]};
// const art={format:base.format,version:1,id:'art',title:'Art',revision:2,environmentImages:[{id:'art/sky',width:1,height:1,pixels:[0,1,2,255]}]};
// console.log(P.bundle([env,art],['sky']).packs.map(p=>p.id),P.reviseEnvironment(env,'sky/dusk',{label:'New'}).revision);
// console.log(P.manifest({...base,materials:[{id:'base/oak',label:' Oak ',friction:{dry:1,wet:0.3}}]}).materials);
// for(const f of [()=>P.bundle([env]),()=>P.bundle([env,{...art,revision:3}]),()=>P.savePaletteLook({id:'sky/sunset',palette:[]},look)])try{f()}catch(e){console.log(e.message)}
// const E=A.environments;
// const img=art.environmentImages[0],preset=env.environments[0],style={description:' Faint ',tags:['dim','blue']};
// console.log(E.image(img),E.definition({...preset,aesthetic:style}),E.references(preset.settings));
// const gallery=P.create({packs:[art]});
// console.log(E.requireImage(gallery,{asset:'art/sky'}));
// for(const f of [()=>E.image({...img,width:2}),()=>E.definition({...preset,aesthetic:{...style,tags:['dim','dim']}}),()=>E.references({look:{horizonBands:{bands:[{image:{asset:'art/sky',revision:0}}]}}}),()=>P.reviseFamily(base,'base/gate',{sockets:{}}),()=>P.reviseFamily(base,'base/gate',{version:8}),()=>P.merge([],{format:'ink-studio/asset-bundle',version:1,packs:[base,base]}),()=>P.manifest({...base,materials:[{id:'base/oak',label:'Oak',friction:5}]})])try{f()}catch(e){console.log(e.message)}

fn text(key:String,value:String)->j.Member {return d.member(key,j.text(value));}
fn num(key:String,value:String)->j.Member {return d.member(key,j.number(value));}
fn artImage()->j.Json {
    return j.object([text("id","art/sky"),num("width","1"),num("height","1"),
        d.member("pixels",j.array(["0","1","2","255"].map(fn(x)=>j.number(x))))]);
}
fn test_image()->Bool {
    let img=artImage();
    let bad=d.overlay(img,[num("width","2")]);
    let material=j.object([text("id","base/oak"),text("label"," Oak "),d.member("friction",j.object([num("dry","1"),num("wet","0.3")]))]);
    return media.image(img,Some("art")).snapshot==img && media.image(bad,None).error=="Invalid environment image dimensions or RGBA bytes: art/sky" &&
        d.text(media.material(material,"base").snapshot,"label")=="Oak";
}
fn header(id:String,revision:String)->j.Json {
    return j.object([text("format","ink-studio/asset-pack"),num("version","1"),text("id",id),num("revision",revision),text("title",string_concat(" ",id))]);
}
fn art(revision:String)->j.Json {return d.overlay(header("art",revision),[d.member("environmentImages",j.array([artImage()]))]);}
fn sky()->j.Json {
    let ref=j.object([text("asset","art/sky"),num("revision","2")]);
    let horizon=j.object([d.member("bands",j.array([j.object([d.member("image",ref)])]))]);
    let settings=j.object([d.member("look",j.object([d.member("horizonBands",horizon)]))]);
    let env=j.object([text("id","sky/dusk"),text("label"," Light "),d.member("settings",settings)]);
    return d.overlay(header("sky","1"),[d.member("environments",j.array([env]))]);
}
fn test_bundle()->Bool {
    let env=sky();
    let source=art("2");
    let normalized=media.definition(f.find(f.values(env,"environments"),"sky/dusk"),Some("sky"));
    let refs=media.references(d.get(normalized.snapshot,"settings"));
    let ref=j.object([text("asset","art/sky"),num("revision","2")]);
    let saved=packs.bundle([env,source],Some(["sky"]));
    return d.text(normalized.snapshot,"label")=="Light" && refs.snapshot==j.array([ref]) &&
        d.get(media.requireImage([source],ref).snapshot,"image")==artImage() &&
        f.ids(f.values(saved.snapshot,"packs"))==["sky","art"] && packs.merge([],saved.snapshot).added==["sky","art"] &&
        packs.bundle([env],None).error=="Unknown environment image: art/sky" &&
        packs.bundle([env,art("3")],None).error=="Environment image art/sky requires pack revision 2, installed 3" &&
        packs.bundle([env,art("3")],Some(["art"])).error=="";
}
fn vector(x:String,y:String,z:String)->j.Json {return j.array([j.number(x),j.number(y),j.number(z)]);}
fn family(name:String)->j.Json {
    let box=j.object([d.member("min",vector("0","0","0")),d.member("max",vector("1","2","1"))]);
    let lamp=j.object([d.member("p",vector("0","1","0")),d.member("dir",vector("0","1","0"))]);
    let plain=j.object([text("id","plain"),d.member("recipe",j.object([text("type","oak")]))]);
    let fancy=j.object([text("id","fancy"),num("weight","3"),d.member("recipe",j.object([text("type","glass")]))]);
    return j.object([text("id",string_concat(name,"/gate")),text("kind","gate"),num("version","2"),d.member("bounds",box),
        d.member("sockets",j.object([d.member("lamp",lamp)])),d.member("requiredSockets",j.array([j.text("lamp")])),d.member("variants",j.array([plain,fancy]))]);
}
fn pack(name:String,from:String)->j.Json {
    let map=if from=="" {j.object([])} else {j.object([text(string_concat(from,"/gate"),string_concat(name,"/gate"))])};
    return d.overlay(header(name,"4"),[d.member("families",j.array([family(name)])),d.member("replacements",map)]);
}
fn base()->j.Json {return pack("base","");}
fn rows()->List<j.Json> {return [pack("snow","night"),base(),pack("night","base")];}
fn test_manifest()->Bool {
    let normalized=packs.manifest(base()).snapshot;
    let gate=f.find(f.values(normalized,"families"),"base/gate");
    let double=d.overlay(base(),[d.member("families",j.array([family("base"),family("base")]))]);
    let bad=d.overlay(base(),[d.member("families",j.array([family("night")]))]);
    return d.text(normalized,"title")=="base" && d.get(gate,"tags")==j.array([]) &&
        f.number(f.find(f.values(gate,"variants"),"plain"),"weight")==1f64 &&
        packs.manifest(double).error=="Duplicate family: base/gate" &&
        packs.manifest(bad).error=="Asset family must be namespaced by its pack: night/gate" &&
        packs.manifest(header("base","0")).error=="Invalid versioned asset pack";
}
fn test_catalog()->Bool {
    let catalog=cat.create([],rows());
    let active=cat.compile(catalog,["night","missing","snow"]);
    let chosen=cat.chooseVariant(active,"base/gate","west",Some(99f64),"absent");
    return catalog.error=="" && active.missing==["missing"] && cat.owner(catalog,"snow/gate")==j.text("snow") &&
        d.text(cat.resolve(active,"base/gate"),"id")=="snow/gate" && d.text(chosen,"id")=="fancy" &&
        d.text(d.get(chosen,"recipe"),"type")=="glass" && d.text(cat.chooseVariant(active,"base/gate","west",Some(99f64),"plain"),"id")=="plain" &&
        cat.chooseVariant(active,"bad","west",None,"")==j.null() && cat.compile(catalog,["base","base"]).error=="Asset pack selection needs unique IDs" &&
        f.ids(f.values(packs.bundle(rows(),Some(["snow"])).snapshot,"packs"))==["snow","base","night"];
}
fn test_conflicts()->Bool {
    let cycle=cat.create([],[pack("base","night"),pack("night","base")]);
    return cat.compile(cycle,["night","base"]).error=="Cyclic asset replacement" &&
        cat.create([],[pack("night","base")]).error=="Incompatible asset replacement: base/gate → night/gate" &&
        cat.create([],[base(),base()]).error=="Duplicate asset pack: base" &&
        cat.create([family("base")],[base()]).error=="Duplicate asset family: base/gate" &&
        packs.bundle([base()],Some(["missing"])).error=="Bundle selection needs unique installed pack IDs";
}
fn test_merge()->Bool {
    let gate=edit.reviseFamily(base(),"base/gate",j.object([text("label","Gate")])).snapshot;
    let old=packs.manifest(base()).snapshot;
    let again=edit.reviseFamily(gate,"base/gate",j.object([text("label","Gate")]));
    let conflict=d.overlay(base(),[text("title","other")]);
    let input=j.object([text("format","ink-studio/asset-bundle"),num("version","1"),d.member("packs",j.array([art("2"),conflict]))]);
    let failed=packs.merge([old],input);
    let same=d.overlay(base(),[num("revision","4.0")]);
    return f.number(gate,"revision")==5f64 && f.number(f.find(f.values(gate,"families"),"base/gate"),"version")==3f64 &&
        again.snapshot==gate && packs.merge([old],gate).updated==["base"] && packs.merge([gate],old).keptNewer==["base"] &&
        packs.merge([old],same).unchanged==["base"] && failed.error=="Conflicting content for base revision 4" && failed.packs==[old] && failed.added==[] &&
        edit.reviseFamily(base(),"base/gate",j.object([num("version","8")])).error=="Asset revision needs editable family fields";
}
fn test_revise()->Bool {
    let definition=j.object([text("id","sky/sunset"),text("label"," Sunset "),d.member("palette",j.array([j.text("#ff0000"),j.text("#ffff00")]))]);
    let look=edit.savePaletteLook(definition,None).snapshot;
    let next=edit.reviseLook(look,"sky/sunset",j.object([text("label","Dusk")])).snapshot;
    let empty=d.overlay(definition,[d.member("palette",j.array([]))]);
    let env=edit.reviseEnvironment(sky(),"sky/dusk",j.object([text("label","New")])).snapshot;
    return d.text(look,"title")=="Sunset" && f.number(look,"revision")==1f64 && f.number(next,"revision")==2f64 &&
        d.text(f.find(f.values(next,"looks"),"sky/sunset"),"label")=="Dusk" &&
        edit.savePaletteLook(definition,Some(look)).snapshot==look && edit.savePaletteLook(empty,Some(look)).error=="An approved palette needs at least one swatch" &&
        f.number(env,"revision")==2f64 && d.text(f.find(f.values(env,"environments"),"sky/dusk"),"label")=="New";
}
fn test_session()->Bool {
    let session=d.empty(3);
    let payload=packs.bundle([base(),pack("night","base")],Some(["night"])).snapshot;
    let active=edit.install(session,[],payload,["night"]);
    let saved=d.restoreSession(session,d.exportSession(active));
    let prior=d.undo(saved);
    let restored=d.redo(prior);
    let failed=edit.install(restored,[],d.overlay(base(),[text("title","other")]),[]);
    return active.error=="" && prior.current==session.current && restored.current==active.current && restored.error=="" &&
        d.text(cat.resolve(edit.restore(restored,[]),"base/gate"),"id")=="night/gate" &&
        edit.exportBundle(restored,Some(["night"])).snapshot==payload && failed.error=="Conflicting content for base revision 4" &&
        failed.current==restored.current && failed.revision==restored.revision;
}
fn test_environment()->Bool {
    let preset=f.find(f.values(sky(),"environments"),"sky/dusk");
    let style=j.object([text("description"," Faint "),d.member("tags",j.array([j.text("dim"),j.text("blue")]))]);
    let repeat=d.overlay(style,[d.member("tags",j.array([j.text("dim"),j.text("dim")]))]);
    let styled=media.definition(d.overlay(preset,[d.member("aesthetic",style)]),None);
    let bad=media.definition(d.overlay(preset,[d.member("aesthetic",repeat)]),None);
    let image=j.object([text("asset","art/sky"),num("revision","0")]);
    let horizon=j.object([d.member("bands",j.array([j.object([d.member("image",image)])]))]);
    let settings=j.object([d.member("look",j.object([d.member("horizonBands",horizon)]))]);
    let gallery=cat.create([],[art("2")]);
    let bound=media.requireImage(gallery.packs,j.object([text("asset","art/sky")]));
    return d.text(d.get(styled.snapshot,"aesthetic"),"description")=="Faint" &&
        bad.error=="An aesthetic needs a description and unique lowercase tags" &&
        media.references(settings).error=="An environment image reference needs an asset ID and optional positive pack revision" &&
        bound.snapshot==cat.getEnvironmentImage(gallery,"art/sky") && d.text(bound.snapshot,"pack")=="art" &&
        f.number(bound.snapshot,"revision")==2f64 && d.get(bound.snapshot,"image")==artImage();
}
fn test_invalid_changes()->Bool {
    let missing=edit.reviseFamily(base(),"base/gate",j.object([d.member("sockets",j.object([]))]));
    let duplicate=j.object([text("format","ink-studio/asset-bundle"),num("version","1"),d.member("packs",j.array([base(),base()]))]);
    let material=j.object([text("id","base/oak"),text("label","Oak"),num("friction","5")]);
    let invalid=packs.manifest(d.overlay(base(),[d.member("materials",j.array([material]))]));
    return missing.error=="Family lacks its required socket: lamp" && packs.merge([],duplicate).error=="Duplicate asset pack: base" &&
        invalid.error=="Invalid physical material base/oak friction";
}
