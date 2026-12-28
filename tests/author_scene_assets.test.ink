module Studio.AuthorSceneAssets;
import "../src/portauthor_scene_layers.ink" as layers;
import "../src/portauthor_scene_links.ink" as links;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_families.ink" as f;
import "../src/portauthor_scene_assets.ink" as assets;
import "../src/portauthor_pack_edits.ink" as edits;
import "../src/portauthor_pack_catalog.ink" as catalog;
// Pinned Studio probe using Node on stdin
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const src=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/'+n+'.js'],{encoding:'utf8'});
// const cache={};function lib(path){const id=path.replace(/^\.\//,'').replace(/\.js$/,''); if(!cache[id]){const m=cache[id]={exports:{}}; Function('require','module',src(id))(lib,m)}return cache[id].exports}
// const A=Function('RenderStages','PixelLook','SplatEffects','const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),src('look-inputs'),...['p00-procedural','p23-authoring-document','p69-material-masks','p89-asset-families','p90-asset-looks','p90-asset-materials','p94-environment-packs','p90-asset-packs','kb-mesh','p91-asset-meshes'].map(read)].join('\n')+'\nreturn KIT.authoring')(lib('render-stages'),lib('pixel-look'),lib('splat-effects'));
// const raw={pos:[1,1,1,5,1,1,1,3,1,5,3,1],tri:[0,1,2,1,3,2],mats:[{rgb:[.1,1,.2]},{rgb:[.99,0,.4]}],tmat:[1,0],sockets:{lamp:{p:[3,3,1],dir:[0,1,0]}}};
// const mesh=A.assetMeshes.recipe(raw,{size:2}); console.log(JSON.stringify(mesh));
// console.log(JSON.stringify(A.assetMeshes.recipe({...raw,vcol:[1,0,0,0,1,0,0,0,1,1,0,0]})));
// const prior={asset:'sky/sunset',params:{fog:.1},inputs:{time:4,params:{x:1}}},change={params:{tint:.2},inputs:{params:{y:2}}};
// for (const v of [change,{asset:'sky/snow'},false])console.log(A.looks.override(prior,v));
// for (const op of [()=>A.assetMeshes.recipe(raw,{size:4}),()=>A.assetMeshes.recipe({...raw,tri:[0,0,0]}),()=>A.looks.override(prior,1)])try{op()}catch(e){console.log(e.message)}
fn nums(values:List<String>)->j.Json {return j.array(values.map(fn(v)=>j.number(v)));}
fn obj(key:String,value:j.Json)->j.Json {return j.object([d.member(key,value)]);}
fn raw()->j.Json {
    let vertices=nums(["1","1","1","5","1","1","1","3","1","5","3","1"]);
    let materials=j.array([obj("rgb",nums(["0.1","1","0.2"])),obj("rgb",nums(["0.99","0","0.4"]))]);
    let socket=j.object([d.member("p",nums(["3","3","1"])),d.member("dir",nums(["0","1","0"]))]);
    return j.object([d.member("pos",vertices),d.member("tri",nums(["0","1","2","1","3","2"])),d.member("mats",materials),d.member("tmat",nums(["1","0"])),d.member("sockets",obj("lamp",socket))]);
}
fn test_recipe()->Bool {
    let recipe=assets.recipe(raw(),Some(2f64));
    let mesh=recipe.snapshot;
    let vertex=d.overlay(raw(),[d.member("vcol",nums(["1","0","0","0","1","0","0","0","1","1","0","0"]))]);
    let flat=assets.recipe(vertex,None).snapshot;
    let gray=nums(["0.3333333333333333","0.3333333333333333","0.3333333333333333"]);
    return recipe.error=="" && d.get(mesh,"positions")==nums(["-1","0","0","1","0","0","-1","1","0","1","1","0"]) &&
        d.get(mesh,"colors")==j.array([nums(["1","0","0.4"]),nums(["0.13333333333333333","1","0.2"])]) && d.get(mesh,"faceColors")==nums(["0","1"]) &&
        d.get(d.get(d.get(mesh,"sockets"),"lamp"),"p")==nums(["0","1","0"]) &&
        d.get(flat,"colors")==j.array([gray]) && d.get(flat,"faceColors")==nums(["0","0"]) &&
        assets.recipe(raw(),Some(4f64)).error=="Asset mesh size must be between 0.05 and 3" &&
        assets.recipe(d.overlay(raw(),[d.member("tri",nums(["0","0","0"]))]),None).error=="Mesh surface area is outside the asset budget";
}
fn test_override()->Bool {
    let inputs=j.object([d.member("time",j.number("4")),d.member("params",obj("x",j.number("1")))]);
    let before=j.object([d.member("asset",j.text("sky/sunset")),d.member("params",obj("fog",j.number("0.1"))),d.member("inputs",inputs)]);
    let patch=j.object([d.member("params",obj("tint",j.number("0.2"))),d.member("inputs",obj("params",obj("y",j.number("2"))))]);
    let value=assets.override(Some(before),Some(patch)).fold(fn(v)=>v,fn(e)=>None).fold(fn(v)=>v,fn(unit)=>j.null());
    let other=obj("asset",j.text("sky/snow"));
    return f.number(d.get(value,"params"),"tint")==0.2f64 && f.number(d.get(value,"params"),"fog")==0.1f64 &&
        f.number(d.get(value,"inputs"),"time")==4f64 && d.get(d.get(value,"inputs"),"params")==j.object([d.member("x",j.number("1")),d.member("y",j.number("2"))]) &&
        assets.override(Some(before),Some(other)).fold(fn(v)=>v==Some(other),fn(e)=>false) &&
        assets.override(Some(before),Some(j.boolean(false))).fold(fn(v)=>v==Some(j.boolean(false)),fn(e)=>false) &&
        assets.override(Some(before),Some(j.number("1"))).fold(fn(v)=>false,fn(e)=>e=="Expected a look binding override");
}

// Continue the pinned Node probe with the selected variant reimport.
// const family={id:'town/gate',version:1,kind:'gate',bounds:{min:[-1,0,0],max:[1,1,0]},variants:[{id:'day',weight:2,recipe:{type:'oak'}}]};
// const pack={format:'ink-studio/asset-pack',version:1,id:'town',title:'Town',revision:4,families:[family]};
// const next=A.assetPacks.reviseFamily(pack,family.id,{variants:[{...family.variants[0],recipe:mesh}]});
// const installed=A.assetPacks.merge([pack],next).packs, saved=A.assetPacks.bundle(installed);
// const cat=A.assetPacks.create({packs:saved.packs});console.log(cat.packs[0].revision,cat.get('town/gate').version,cat.compile(['town']).choose('town/gate','north',1,'day'));
fn pack()->j.Json {
    let variant=j.object([d.member("id",j.text("day")),d.member("weight",j.number("2")),d.member("recipe",obj("type",j.text("oak")))]);
    let bounds=j.object([d.member("min",nums(["-1","0","0"])),d.member("max",nums(["1","1","0"]))]);
    let family=j.object([d.member("id",j.text("town/gate")),d.member("version",j.number("1")),d.member("kind",j.text("gate")),
        d.member("bounds",bounds),d.member("variants",j.array([variant]))]);
    return j.object([d.member("format",j.text("ink-studio/asset-pack")),d.member("version",j.number("1")),d.member("id",j.text("town")),
        d.member("title",j.text("Town")),d.member("revision",j.number("4")),d.member("families",j.array([family]))]);
}
fn test_mesh_replacement()->Bool {
    let empty=d.empty(3);
    let before=edits.install(empty,[],pack(),["town"]);
    let changed=assets.replaceMesh(before,[],"town","town/gate","day",raw(),Some(2f64));
    let saved=edits.exportBundle(changed,None);
    let reopened=edits.install(empty,[],saved.snapshot,["town"]);
    let active=edits.restore(reopened,[]);
    let family=catalog.resolve(active,"town/gate");
    let variant=catalog.chooseVariant(active,"town/gate","north",Some(1f64),"day");
    let bad=assets.replaceMesh(reopened,[],"town","town/gate","day",raw(),Some(4f64));
    return reopened.error=="" && reopened.current==changed.current && d.undo(changed).current==before.current &&
        f.number(f.find(edits.installed(reopened),"town"),"revision")==5f64 && f.number(family,"version")==2f64 &&
        d.text(variant,"id")=="day" && f.number(variant,"weight")==2f64 && d.get(variant,"recipe")==assets.recipe(raw(),Some(2f64)).snapshot &&
        bad.error=="Asset mesh size must be between 0.05 and 3" && bad.current==reopened.current;
}

// Continue the same original probe for scene look resolution.
// const sunset=A.assetPacks.savePaletteLook({id:'sky/sunset',label:'Sunset',palette:['#ff0000','#ffff00']});
// const looks=A.assetPacks.create({packs:[sunset]});
// const ref={asset:'sky/sunset',revision:1,strength:.5,palette:['#112233']};
// console.log(A.looks.bind(ref,looks),JSON.stringify(A.looks.scene({asset:ref,stable:true},looks)),A.looks.scene({asset:{...ref,strength:0}},looks));
// for(const v of [{...ref,revision:3},{...ref,params:{hue:1}},'sky/unknown'])try{A.looks.bind(v,looks)}catch(e){console.log(e.message)}
fn test_installed_look()->Bool {
    let id=j.text("sky/sunset");
    let key=j.object([d.member("id",id),d.member("label",j.text("Sunset")),d.member("palette",j.array([j.text("#ff0000"),j.text("#ffff00")]))]);
    let sunset=edits.savePaletteLook(key,None).snapshot;
    let source=obj("look",obj("stable",j.boolean(true)));
    let installed=edits.install(layers.install(d.empty(4),source,j.object([])),[],sunset,[]);
    let ref=j.object([d.member("asset",id),d.member("revision",j.number("1")),d.member("strength",j.number("0.5")),d.member("palette",j.array([j.text("#112233")]))]);
    let changed=assets.setLook(installed,ref);
    let restored=d.restoreSession(d.empty(4),d.exportSession(changed));
    let look=d.get(links.snapshot(restored),"look");
    let library=catalog.create([],edits.installed(restored));
    let bound=assets.bind(Some(ref),library);
    let actual=assets.scene(look,library);
    let expected=j.object([d.member("palette",j.array([j.text("#112233")])),d.member("assetId",id)]);
    let stale=assets.setLook(restored,obj("revision",j.number("3")));
    return d.get(look,"asset")==ref && f.number(bound.snapshot,"strength")==0.5f64 &&
        d.get(actual.snapshot,"stable")==j.boolean(true) && d.get(d.get(actual.snapshot,"paletteConstraints"),"default")==expected &&
        stale.current==changed.current && stale.error=="Look asset sky/sunset requires pack revision 3, installed 1" &&
        assets.bind(Some(j.text("sky/unknown")),library).error=="Unknown look asset: sky/unknown" &&
        assets.setLook(restored,obj("params",obj("hue",j.number("1")))).error=="Unknown look parameter: hue" &&
        links.snapshot(d.undo(restored))==source;
}
