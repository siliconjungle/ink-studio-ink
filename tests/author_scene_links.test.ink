module Studio.AuthorSceneLinks;
import "../src/portauthor_scene_frames.ink" as frames;
import "../src/portauthor_scene_layers.ink" as layers;
import "std:json" as j;
import "../src/portauthor_scene_links.ink" as s;
import "../src/portauthor_families.ink" as f;
import "../src/portauthor_billboards.ink" as b;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_prefabs.ink" as p;
import "../src/portauthor_placement.ink" as place;
// Original Node probe from studio
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const src=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/'+n+'.js'],{encoding:'utf8'});
// const cache={};function lib(path){const id=path.replace(/^\.\//,'').replace(/\.js$/,''); if(!cache[id]){const m=cache[id]={exports:{}}; Function('require','module',src(id))(lib,m)}return cache[id].exports}
// const A=Function('CameraLens','TargetSelectors','const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),...['p00-procedural','p23-authoring-document','pu0-world-data','kc-data','p04e-component-transforms','p04ez-mesh-pivot','p23-procedural-parts','p23-object-points','p23-custom-properties','p02-quaternion','p24-live-scene-graph','p23-scene-prefabs','p23-scene-instances','p23-prefab-billboards','p23-scene-layers','p23-tilesets','p23-tileset-faces'].map(read)].join('\n')+'\nreturn KIT.authoring')(lib('camera-lens'),lib('target-selectors'));
// const S=A.scenePrefabs,L=A.sceneLayers,B=A.prefabBillboards;
// const instances={lamp:{prefab:'post',parent:'hall',transform:{translation:[1,0,0]}},hall:{prefab:'post',transform:{translation:[3,0,0]}},east:{mirror:{source:'lamp',plane:{origin:[1,0,0],normal:[2,0,0]}}},sign:{prefab:'post',parent:'hall'}};
// const scene={id:'town',prefabs:{post:{revision:1,solids:{pole:{type:'box'}}}},instances,sceneLayers:{layers:{yard:{parent:'outside'},outside:{visible:false}},members:{hall:'yard',sign:null}}};
// const prepared=L.prepare(scene);
// console.log([...prepared.branches.values()],prepared.branch('outside'),prepared.branch(null),L.reconcile(scene,{...instances,door:{prefab:'post'}},'lamp'));
// console.log(JSON.stringify(B.plan(scene,{}, {instances:['lamp'],billboard:{mode:'full'}})));
// console.log(B.plan(scene,{},{instances:['east'],billboard:null}).report);
// console.log(L.plan(scene,{},{action:'move',from:'outside',layer:null}).report.moved);
// const hidden=L.visibility(scene,S.expand(scene).instances); console.log([...hidden.solids]);
// console.log(L.visibleBreakables({solids:[{id:'sign.pole'}]},{groups:[{id:'a',parts:['solid:sign.pole','part:lamp']},{id:'b',parts:['solid:hall.pole']}],links:[['a','b']]}));
// const camera={eye:[0,0,10],back:[1,0,0],right:[0,0,-1],up:[0,1,0]};
// const posed=S.placements({...instances,hall:{...instances.hall,billboard:{}}},{camera});console.log([...posed].map(([key,v])=>[key,v.mesh.position,v.basis]));
// console.log(S.tilesetRequirements({usesTilesets:['town']},{gate:{directionalUV:{tileset:'door'},materials:[{texture:{tileset:'town'}}],bindings:[{domain:'faces',data:{format:'ink-studio/tileset-face-source',version:1,selection:{tileset:'art'}}}]}}));
fn t(key:String,value:String)->j.Member {return d.member(key,j.text(value));}
fn obj(key:String,value:j.Json)->j.Json {return j.object([d.member(key,value)]);}
fn vec(x:String)->j.Json {return j.array([j.number(x),j.number("0"),j.number("0")]);}
fn instances()->j.Json {
    let lamp=j.object([t("prefab","post"),t("parent","hall"),d.member("transform",obj("translation",vec("1")))]);
    let hall=j.object([t("prefab","post"),d.member("transform",obj("translation",vec("3")))]);
    let plane=j.object([d.member("origin",vec("1")),d.member("normal",vec("2"))]);
    let east=obj("mirror",j.object([t("source","lamp"),d.member("plane",plane)]));
    let sign=j.object([t("prefab","post"),t("parent","hall")]);
    return j.object([d.member("lamp",lamp),d.member("hall",hall),d.member("east",east),d.member("sign",sign)]);
}
fn scene()->j.Json {
    let layerMap=j.object([d.member("yard",j.object([t("parent","outside")])),d.member("outside",obj("visible",j.boolean(false)))]);
    let members=j.object([t("hall","yard"),d.member("sign",j.null())]);
    let post=j.object([d.member("revision",j.number("1")),d.member("solids",obj("pole",j.object([t("type","box")])))]);
    return j.object([t("id","town"),d.member("prefabs",obj("post",post)),d.member("instances",instances()),d.member("sceneLayers",j.object([d.member("layers",layerMap),d.member("members",members)]))]);
}
fn camera()->p.Camera {return p.Camera{eye:[0f64,0f64,10f64],back:[1f64,0f64,0f64],right:[0f64,0f64,-1f64],up:[0f64,1f64,0f64]};}
fn test_poses()->Bool {
    let rule=s.read(j.object([]));
    let hall=s.field(d.get(instances(),"hall"),"billboard",j.object([]));
    let posed=s.placements(s.field(instances(),"hall",hall),Some(camera()));
    let frame=p.authored([3f64,0f64,0f64],place.zero(),1f64,place.zero());
    let direct=s.orient(frame,place.zero(),rule.snapshot,camera());
    let defaultFrame=p.Placement{value:frame,source:0,valid:false};
    return d.text(rule.snapshot,"mode")=="upright" && d.text(rule.snapshot,"facing")=="direction" &&
        s.read(obj("snapDegrees",j.number("181"))).error!="" && posed.error=="" &&
        direct==posed.frames.at_or(1,defaultFrame).value && p.same(direct.basis,[0f64,0f64,1f64,0f64,1f64,0f64,-1f64,0f64,0f64]) &&
        p.same(posed.frames.at_or(0,defaultFrame).value.position,[3f64,0f64,-1f64]) && p.same(posed.frames.at_or(2,defaultFrame).value.position,[-1f64,0f64,-1f64]);
}
fn request(key:String,value:j.Json)->j.Json {return j.object([d.member("instances",j.array([j.text(key)])),d.member("billboard",value)]);}
fn test_billboards()->Bool {
    let result=b.plan(scene(),j.object([]),request("lamp",j.object([t("mode","full")])));
    let rows=f.values(result.report,"instances");
    let lamp=rows.at_or(0,j.null());
    let east=rows.at_or(1,j.null());
    let blocked=b.plan(scene(),j.object([]),request("east",j.null()));
    let issue=f.values(blocked.report,"conflicts").at_or(0,j.null());
    return result.error=="" && d.get(lamp,"origin")==vec("4") && d.text(d.get(lamp,"after"),"facing")=="direction" &&
        d.text(east,"inheritedFrom")=="lamp" && d.get(east,"objects")==j.array([j.text("east.pole")]) &&
        blocked.patch==j.null() && d.text(issue,"reason")=="edit-live-mirror-source" && d.text(issue,"source")=="lamp";
}
fn test_layers()->Bool {
    let current=layers.prepare(scene());
    let outside=j.text("outside");
    let added=s.field(instances(),"door",j.object([t("prefab","post")]));
    let patch=layers.reconcile(scene(),added,Some("lamp"));
    let expanded=s.expand(scene(),j.object([]));
    let hidden=layers.visibility(scene(),expanded.rows);
    return current.error=="" && layers.layerOf(current,"east")==j.text("yard") && layers.isVisible(current,"sign") &&
        layers.branch(current,outside,true).ids==["east","hall","lamp"] && layers.branch(current,outside,false).ids==[] &&
        layers.branch(current,j.null(),true).ids==["sign"] && layers.branch(current,j.text("lost"),true).error=="Unknown scene layer lost" &&
        d.text(d.get(d.get(patch.snapshot,"sceneLayers"),"members"),"door")=="yard" &&
        hidden.fold(fn(v)=>v.solids==["lamp.pole","hall.pole","east.pole"] && v.instances==["lamp","hall","east"],fn(unit)=>false);
}
fn test_visible_breakables()->Bool {
    let groupA=j.object([t("id","a"),d.member("parts",j.array([j.text("solid:sign.pole"),j.text("part:lamp")]))]);
    let groupB=j.object([t("id","b"),d.member("parts",j.array([j.text("solid:hall.pole")]))]);
    let authored=j.object([d.member("groups",j.array([groupA,groupB])),d.member("links",j.array([j.array([j.text("a"),j.text("b")])]))]);
    let spec=obj("solids",j.array([j.object([t("id","sign.pole")])]));
    let actual=layers.visibleBreakables(spec,authored).fold(fn(v)=>v,fn(unit)=>j.null());
    let kept=s.field(groupA,"parts",j.array([j.text("solid:sign.pole")]));
    return d.get(actual,"groups")==j.array([kept]) && d.get(actual,"links")==j.array([]) &&
        layers.visibleBreakables(obj("solids",j.array([])),authored).fold(fn(v)=>false,fn(unit)=>true);
}
fn test_move()->Bool {
    let move=layers.plan(scene(),j.object([]),j.object([t("action","move"),t("from","outside"),d.member("layer",j.null())]));
    let cycle=layers.plan(scene(),j.object([]),j.object([t("action","set"),t("layer","outside"),t("parent","yard")]));
    let conflict=f.values(cycle.report,"conflicts").at_or(0,j.null());
    return f.strings(d.get(move.report,"moved"))==["east","hall","lamp"] && d.get(move.report,"changed")==j.boolean(true) &&
        cycle.patch==j.null() && d.text(conflict,"reason")=="invalid-layers" && d.text(conflict,"problem")=="Scene layer parent cycle at yard";
}

// Additional original calls after the fixture above
// const saved={format:'ink-studio/tileset-component-selection',version:1,domain:'instances',instances:[{instanceKind:'prefab',instance:'lamp'},{instanceKind:'prefab',instance:'hall'}]};
// console.log(A.sceneInstances.prefabSelection(scene,{selection:saved}),L.plan(scene,{},{action:'set',layer:'outside',parent:'yard'}).report.conflicts);
// console.log(L.plan(scene,{},{action:'insertion',layer:'yard'}).patch);
// console.log(B.read({}), B.orient(S.placements(instances).get('lamp'),instances.lamp,B.read({mode:'full',facing:'position',snapDegrees:45}),camera).mesh);
// for (const op of [()=>L.prepare({...scene,sceneLayers:{members:{lost:'yard'}}}),()=>B.read({snapDegrees:181}),()=>A.sceneInstances.prefabSelection(scene,{instances:['hall','hall']})])try{op()}catch(e){console.log(e.message)}
fn saved()->j.Json {
    let ids=["lamp","hall"].map(fn(id)=>j.object([t("instanceKind","prefab"),t("instance",id)]));
    return j.object([t("format","ink-studio/tileset-component-selection"),d.member("version",j.number("1")),t("domain","instances"),d.member("instances",j.array(ids))]);
}
fn test_full_snap()->Bool {
    let frame=p.authored([4f64,0f64,0f64],place.zero(),1f64,place.zero());
    let rule=s.read(j.object([t("mode","full"),t("facing","position"),d.member("snapDegrees",j.number("45"))]));
    let facing=s.orient(frame,place.zero(),rule.snapshot,camera());
    let nz=f64_from_bits(9223372036854775808);
    return rule.error=="" && facing.position==frame.position &&
        facing.matrix==[1f64,0f64,nz,0f64,1f64,0f64,0f64,nz,1f64];
}
fn test_saved_selection()->Bool {
    let picked=s.prefabSelection(scene(),obj("selection",saved()));
    let repeated=s.prefabSelection(scene(),obj("instances",j.array([j.text("hall"),j.text("hall")])));
    let missing=s.field(scene(),"sceneLayers",obj("members",j.object([t("lost","yard")])));
    return picked.ids==["hall","lamp"] && d.get(picked.rows.at_or(0,j.null()),"target")==vec("3") && d.get(picked.rows.at_or(1,j.null()),"target")==vec("4") &&
        repeated.error=="Select 1–512 distinct prefab instance IDs" && layers.prepare(missing).error=="Invalid layer membership for prefab instance lost";
}
fn test_sheets()->Bool {
    let data=j.object([t("format","ink-studio/tileset-face-source"),d.member("version",j.number("1")),d.member("selection",j.object([t("tileset","art")]))]);
    let face=j.object([t("domain","faces"),d.member("data",data)]);
    let mesh=j.object([d.member("directionalUV",j.object([t("tileset","door")])),d.member("materials",j.array([obj("texture",j.object([t("tileset","town")]))])),d.member("bindings",j.array([face]))]);
    let requirements=s.tilesetRequirements(obj("usesTilesets",j.array([j.text("town")])),obj("gate",mesh));
    return requirements==Some(["art","door","town"]) && s.tilesetRequirements(j.object([]),j.object([]))==None &&
        s.tilesetRequirements(j.object([]),obj("gate",obj("bindings",j.array([s.field(face,"review",j.boolean(true))]))))==None;
}
fn test_retained_scene()->Bool {
    let empty=d.empty(5);
    let external=j.object([]);
    let start=layers.install(empty,scene(),external);
    let draft=d.begin(start,"Dress gate");
    let rule=j.object([d.member("selection",saved()),d.member("billboard",j.object([]))]);
    let posed=s.commit(draft,b.plan(s.snapshot(draft),external,rule),"Orient");
    let insertion=layers.plan(s.snapshot(posed),external,j.object([t("action","insertion"),t("layer","yard")]));
    let staged=s.commit(posed,insertion,"Insert");
    let next=s.field(d.get(s.snapshot(staged),"instances"),"door",j.object([t("prefab","post")]));
    let edited=d.commit(layers.replaceInstances(staged,next,None,external));
    let restored=d.restoreSession(empty,d.exportSession(edited));
    let value=s.snapshot(restored);
    let lamp=d.get(d.get(value,"instances"),"lamp");
    return restored.error=="" && restored.revision==2f64 && d.text(d.get(lamp,"billboard"),"mode")=="upright" &&
        layers.layerOf(layers.prepare(value),"door")==j.text("yard") && s.snapshot(d.undo(restored))==scene() &&
        s.snapshot(d.redo(d.undo(restored)))==value && d.get(value,"prefabs")==d.get(scene(),"prefabs");
}

// Pinned plan probes after the same scene setup.
// for(const req of [{instance:'lamp',parent:null},{instance:'hall',parent:'east'},{instance:'east',parent:null},{instance:'lamp',parent:'missing'}]){const {report,patch}=S.planReparent(scene,{},req);console.log(report.instances.map(v=>v.instance),report.conflicts,patch?.instances.lamp)}
// for(const req of [{instance:'east',action:'commit'},{instance:'west',source:'lamp',plane:{origin:[1,0,0],normal:[2,0,0]}},{instance:'sign',source:'hall'}]){const {report,patch}=S.planMirror(scene,{},req);console.log(report.conflicts,patch?.instances[req.instance],report.instances.map(v=>v.afterWorld.position))}
fn reason(plan:s.Plan)->String {return d.text(f.values(plan.report,"conflicts").at_or(0,j.null()),"reason");}
fn test_reparent()->Bool {
    let env=j.object([]);
    let root=frames.planReparent(scene(),env,j.object([t("instance","lamp"),d.member("parent",j.null())]));
    let lamp=d.get(d.get(root.patch,"instances"),"lamp");
    let cycle=frames.planReparent(scene(),env,j.object([t("instance","hall"),t("parent","east")]));
    let mirror=frames.planReparent(scene(),env,j.object([t("instance","east"),d.member("parent",j.null())]));
    let missing=frames.planReparent(scene(),env,j.object([t("instance","lamp"),t("parent","missing")]));
    return !d.has(lamp,"parent") && d.get(d.get(lamp,"transform"),"translation")==vec("4") &&
        f.values(root.report,"instances").map(fn(v)=>d.text(v,"instance"))==["lamp","east"] &&
        reason(cycle)=="parent-cycle" && cycle.patch==j.null() && reason(mirror)=="commit-live-mirror-first" && reason(missing)=="unknown-parent";
}
fn test_mirror_commit()->Bool {
    let env=j.object([]);
    let start=layers.install(d.empty(4),scene(),env);
    let linked=frames.planMirror(scene(),env,j.object([t("instance","west"),t("source","lamp"),d.member("plane",j.object([d.member("origin",vec("1")),d.member("normal",vec("2"))]))]));
    let link=s.commit(start,linked,"Link mirror");
    let plan=frames.planMirror(s.snapshot(link),env,j.object([t("instance","east"),t("action","commit")]));
    let changed=s.commit(link,plan,"Detach mirror");
    let restored=d.restoreSession(d.empty(4),d.exportSession(changed));
    let rows=d.get(s.snapshot(restored),"instances");
    let east=d.get(rows,"east");
    let blocked=frames.planMirror(scene(),env,j.object([t("instance","sign"),t("source","hall")]));
    return d.get(d.get(d.get(d.get(rows,"west"),"mirror"),"plane"),"normal")==vec("1") && !d.has(east,"mirror") &&
        d.get(east,"flipX")==j.boolean(true) && d.get(d.get(east,"transform"),"translation")==vec("-2") &&
        reason(blocked)=="instance-in-use" && d.undo(restored).current==link.current;
}

// for(const value of [{...scene,instances:{orphan:{prefab:'lost'}}},{...scene,prefabs:{post:{...scene.prefabs.post,usesTilesets:['town']}}}])try{S.expand(value)}catch(e){console.log(e.problems?.[0]?.problem??e.message)}
fn test_missing_dependencies()->Bool {
    let post=d.get(d.get(scene(),"prefabs"),"post");
    let requires=s.field(post,"usesTilesets",j.array([j.text("town")]));
    let missing=s.field(scene(),"prefabs",obj("post",requires));
    let error=layers.install(d.empty(3),missing,j.object([]));
    let orphan=s.field(scene(),"instances",obj("orphan",j.object([t("prefab","lost")])));
    return error.error=="Visual prefab post requires tileset town" && error.revision==0f64 &&
        s.expand(orphan,j.object([])).error=="Unknown visual prefab or invalid instance";
}
