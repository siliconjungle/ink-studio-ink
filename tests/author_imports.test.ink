module Studio.AuthorImports;
import "../src/portauthor_imports.ink" as a;
import "../src/portauthor_document.ink" as d;
import "std:json" as j;

// Node probe from studio. Source adapters expose named frames from the
// imported asset independently of the GLB table indices.
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const K=Function('const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),...['p00-procedural','p23-authoring-document','p02-quaternion','p24-live-scene-graph','p91a-asset-revisions','p24-project-bundles'].map(read)].join('\n')+'\nreturn KIT')();
// const R=K.authoring.assetRevisions, B=K.authoring.projectBundles;
// const raw={format:R.format,version:1,asset:'town/hall',revision:2,parts:{wall:{materials:['red'],sockets:['lamp']}}};
// function source(revision,materials,sockets,height){
//  const manifest=R.manifest({...raw,revision,parts:{wall:{materials,sockets}}});
//  const socket={lamp:K.sceneGraph.transform({position:[1,height,0]})};
//  return {manifest,part:id=>id==='wall'?{...manifest.parts.wall,frames:{socket}}:null};
// }
// const current=source(2,['red'],['lamp'],1), next=source(3,['blue'],['lamp'],2);
// const scene={assetParts:{gate:{asset:raw.asset,revision:2,file:'v2.glb',part:'wall',transform:{position:[10,3,1],scale:2},bindings:{hang:{kind:'socket',target:'lamp'},shade:{kind:'material',target:'red',required:false},trim:{kind:'material',target:'blue',required:false}}}}};
// const opts={instance:'gate',current,next,file:'v3.glb',expect:2};
// console.log(JSON.stringify(R.replace(scene,opts)));
// const bad=source(4,['red'],[],0);
// console.log(R.preview(scene,{...opts,next:bad}).blockers);
// for(const f of [()=>R.manifest({...raw,parts:{wall:{materials:['red','red']}}}),()=>R.checkScene(scene),()=>R.replace(scene,{...opts,expect:1}),()=>R.replace(scene,{...opts,next:bad}),()=>B.resolvePath('a/b.json','../../x')])try{f()}catch(e){console.log(e.message)}
// console.log(B.resolvePath('rooms/a/b.json','../kit/./bell.wav'));
fn field(key:String,v:j.Json)->j.Json {return j.object([d.member(key,v)]);}
fn put(row:j.Json,key:String,v:j.Json)->j.Json {return d.overlay(row,[d.member(key,v)]);}
fn xyz(x:String,y:String,z:String)->j.Json {return j.array([j.number(x),j.number(y),j.number(z)]);}
fn raw(revision:String,color:String,lamp:Bool)->j.Json {
    let wall=j.object([d.member("materials",j.array([j.text(color)])),d.member("sockets",if lamp {j.array([j.text("lamp")])} else {j.array([])})]);
    return j.object([d.member("format",j.text("ink-studio/asset-revision")),d.member("version",j.number("1")),
        d.member("asset",j.text("town/hall")),d.member("revision",j.number(revision)),d.member("parts",field("wall",wall))]);
}
fn source(revision:String,color:String,lamp:Bool,height:String)->a.Source {
    let frame=field("position",xyz("1",height,"0"));
    return a.Source{manifest:a.manifest(raw(revision,color,lamp)).snapshot,frames:field("wall",field("socket",field("lamp",frame)))};
}
fn current()->a.Source {return source("2","red",true,"1");}
fn optional(color:String)->j.Json {
    return j.object([d.member("kind",j.text("material")),d.member("target",j.text(color)),d.member("required",j.boolean(false))]);
}
fn gate()->j.Json {
    let hang=j.object([d.member("kind",j.text("socket")),d.member("target",j.text("lamp"))]);
    let bindings=j.object([d.member("hang",hang),d.member("shade",optional("red")),d.member("trim",optional("blue"))]);
    let transform=j.object([d.member("position",xyz("10","3","1")),d.member("scale",j.number("2"))]);
    return j.object([d.member("asset",j.text("town/hall")),d.member("revision",j.number("2")),d.member("file",j.text("v2.glb")),
        d.member("part",j.text("wall")),d.member("transform",transform),d.member("bindings",bindings)]);
}
fn scene()->j.Json {return field("assetParts",field("gate",gate()));}
fn test_manifest()->Bool {
    let bad=field("wall",field("materials",j.array([j.text("red"),j.text("red")])));
    let good=a.manifest(raw("2","red",true));
    return good.error=="" && d.get(d.get(d.get(good.snapshot,"parts"),"wall"),"bones")==j.array([]) &&
        a.manifest(put(raw("2","red",true),"parts",bad)).error=="Part wall needs distinct materials IDs" &&
        a.manifest(good.snapshot)==good;
}
fn test_linked_placement()->Bool {
    let rows=a.placements(scene());
    let row=d.get(rows.snapshot,"gate");
    let resolved=a.resolve("gate",row,current());
    let bindings=d.get(resolved.snapshot,"bindings");
    let mount=d.get(bindings,"hang");
    return rows.error=="" && resolved.error=="" && d.get(mount,"required")==j.boolean(true) &&
        d.get(d.get(mount,"resolved"),"position")==xyz("12","5","1") && d.text(d.get(bindings,"shade"),"status")=="bound" &&
        d.text(d.get(bindings,"trim"),"status")=="missing" && a.checkScene(scene(),field("gate",field("part",resolved.snapshot)))=="" &&
        a.checkScene(scene(),j.object([]))=="Load the pinned asset part for placement gate" &&
        a.resolve("gate",row,source("3","red",true,"1")).error=="Placement gate needs town/hall revision 2";
}
fn request()->a.Request {
    return a.Request{instance:"gate",current:current(),next:source("3","blue",true,"2"),file:"v3.glb",expect:Some(2f64)};
}
fn test_preview()->Bool {
    let report=a.preview(scene(),request());
    let hang=report.bindings.at_or(0,j.null());
    let materials=d.get(report.elements,"materials");
    return report.canReplace && report.fromRevision==2f64 && report.toRevision==3f64 &&
        report.bindings.map(fn(b)=>d.text(b,"status"))==["retained","lost","restored"] &&
        d.get(hang,"frameChanged")==j.boolean(true) && d.get(d.get(hang,"before"),"position")==xyz("12","5","1") &&
        d.get(d.get(hang,"after"),"position")==xyz("12","7","1") &&
        d.get(materials,"removed")==j.array([j.text("red")]) && d.get(materials,"added")==j.array([j.text("blue")]) &&
        d.get(d.get(report.elements,"sockets"),"retained")==j.array([j.text("lamp")]);
}
fn test_blockers()->Bool {
    let req=request();
    let bad=a.Request{..req,next:source("4","red",false,"0")};
    let result=a.replace(scene(),bad);
    let block=result.report.blockers.at_or(0,j.null());
    return result.scene==scene() && result.error=="Asset replacement blocked for gate" && !result.report.canReplace &&
        d.text(block,"code")=="missing-required-binding" && d.text(block,"binding")=="hang" &&
        a.preview(scene(),a.Request{..req,expect:Some(1f64)}).error=="Stale asset revision for gate. Expected 1, found 2";
}
fn test_edit_reopen()->Bool {
    let req=request();
    let changed=a.replace(scene(),req);
    let expected=put(put(gate(),"file",j.text("v3.glb")),"revision",j.number("3"));
    let doc=d.document(d.documentView(put(d.empty(3).current,"environment",scene())),3);
    let edited=a.edit(doc,req);
    let opened=d.restoreSession(d.empty(3),d.exportSession(edited));
    let saved=d.get(opened.current,"environment");
    let loaded=a.resolve("gate",d.get(d.get(saved,"assetParts"),"gate"),req.next);
    return changed.error=="" && d.get(d.get(changed.scene,"assetParts"),"gate")==expected &&
        opened.revision==1f64 && saved==changed.scene && loaded.error=="" &&
        a.checkScene(saved,field("gate",field("part",loaded.snapshot)))=="" && d.undo(opened).current==doc.current &&
        d.redo(d.undo(opened)).current==edited.current;
}
// const changed=R.resolve('gate',scene.assetParts.gate,current);
// changed.bindings.hang.target='bell';
// const absent={manifest:{...next.manifest,parts:{other:{}}},part:()=>null};
// console.log(R.preview(scene,{...opts,next:absent}).blockers);
// for(const f of [()=>R.checkScene(scene,{gate:{part:changed}}),()=>R.resolve('gate',{...scene.assetParts.gate,revision:3},absent)])try{f()}catch(e){console.log(e.message)}
fn test_missing_part()->Bool {
    let req=request();
    let absent=a.Source{manifest:put(req.next.manifest,"parts",field("other",j.object([]))),frames:j.object([])};
    let candidate=a.Request{..req,next:absent};
    let blocks=a.preview(scene(),candidate).blockers;
    return a.resolve("gate",put(gate(),"revision",j.number("3")),absent).error=="Missing asset part wall for gate" &&
        length(blocks)==2 && d.text(blocks.at_or(0,j.null()),"code")=="missing-part" &&
        d.text(blocks.at_or(0,j.null()),"part")=="wall" && d.text(blocks.at_or(1,j.null()),"binding")=="hang" &&
        a.replace(scene(),candidate).scene==scene();
}
fn test_changed_binding()->Bool {
    let loaded=a.resolve("gate",gate(),current()).snapshot;
    let bindings=d.get(loaded,"bindings");
    let changed=put(d.get(bindings,"hang"),"target",j.text("bell"));
    let stale=put(loaded,"bindings",put(bindings,"hang",changed));
    let missing=a.resolve("gate",gate(),source("2","red",false,"0")).snapshot;
    return a.checkScene(scene(),field("gate",field("part",stale)))=="Reload changed bindings for asset part gate" &&
        a.checkScene(scene(),field("gate",field("part",missing)))=="Missing required binding gate/hang";
}
// const bones=R.manifest({...raw,parts:{arm:{bones:['elbow']}}});
// const rig={manifest:bones,part:()=>({...bones.parts.arm,frames:{bone:{elbow:K.sceneGraph.transform({position:[1,2,3]})}}})};
// const arm={...scene.assetParts.gate,part:'arm',bindings:{bend:{kind:'bone',target:'elbow'}},transform:{rotation:[0,0,1,0],scale:[2,3,1]}};
// console.log(R.resolve('gate',arm,rig).bindings.bend.resolved);
// for(const transform of [{scale:0},{rotation:[0,0,0,0]},{scale:[1,1,1e-8]},{matrix:[0,0,0,0,0,0,0,0,0]}])try{R.resolve('gate',{...arm,transform},rig)}catch(e){console.log(e.message)}
fn test_bone()->Bool {
    let parts=field("arm",field("bones",j.array([j.text("elbow")])));
    let rawRig=put(raw("2","red",true),"parts",parts);
    let local=field("arm",field("bone",field("elbow",field("position",xyz("1","2","3")))));
    let rig=a.Source{manifest:a.manifest(rawRig).snapshot,frames:local};
    let binding=put(field("kind",j.text("bone")),"target",j.text("elbow"));
    let arm=put(put(gate(),"part",j.text("arm")),"bindings",field("bend",binding));
    let q=j.array([j.number("0"),j.number("0"),j.number("1"),j.number("0")]);
    let pose=put(field("rotation",q),"scale",xyz("2","3","1"));
    let result=a.resolve("gate",put(arm,"transform",pose),rig);
    let frame=d.get(d.get(d.get(result.snapshot,"bindings"),"bend"),"resolved");
    return result.error=="" && d.get(frame,"position")==xyz("-2","-6","3") &&
        d.get(frame,"matrix")==a.array([-2f64,0f64,0f64,0f64,-3f64,0f64,0f64,0f64,1f64]) &&
        a.resolve("gate",put(arm,"transform",field("scale",j.number("0"))),rig).error=="Scene hierarchy: scale must be finite and nonzero";
}
fn test_json_revision()->Bool {
    let loaded=a.resolve("gate",gate(),current()).snapshot;
    let row=put(gate(),"revision",j.number("2.0"));
    let copy=field("assetParts",field("gate",row));
    return a.checkScene(copy,field("gate",field("part",loaded)))=="";
}
