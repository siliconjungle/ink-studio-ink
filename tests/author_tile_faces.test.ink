module Studio.AuthorTileFaces;
import "../src/portauthor_tile_remap.ink" as remap;
import "../src/portauthor_tile_session.ink" as session;
import "../src/portauthor_tile_wrap.ink" as wrap;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_families.ink" as f;
import "../src/portauthor_tile_palette.ink" as m;
import "../src/portauthor_tile_sources.ink" as src;
import "../src/portauthor_tile_faces.ink" as faces;
import "../src/portauthor_tilesets.ink" as t;
import "../src/portauthor_tile_collections.ink" as c;
import "../src/portauthor_scene_links.ink" as links;
import "../src/portauthor_scene_layers.ink" as layers;
// Pinned JS probe, from studio with node on stdin.
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const src=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/'+n+'.js'],{encoding:'utf8'});
// const cache={};function lib(path){const id=path.replace(/^\.\//,'').replace(/\.js$/,''); if(!cache[id]){const m=cache[id]={exports:{}}; Function('require','module',src(id))(lib,m)}return cache[id].exports}
// const A=Function('TilesetSelection','PixelPalette','SpriteSurface','DrawingPrimitives','TargetSelectors','MaterialUV','const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),...['p00-procedural','p23-authoring-document','p23-construction-plane','p01-procedural-surfaces','p02-procedural-mesh','p04-profile-triangulation','p04a-mesh-topology','p23-tilesets','p23-tileset-collections','p23-tileset-faces'].map(read)].join('\n')+'\nreturn KIT.authoring')(...['tileset-selection','pixel-palette','sprite-surface','drawing-primitives','target-selectors','material-uv'].map(lib));
// const T=A.tilesets,C=A.tilesetCollections,F=A.tilesetFaces;
// const source={version:1,width:4,height:2,encoding:'indexed8',palette:[0x112233,0xff0000,0xabcdef],alpha:[0,192],data:T.encodeRaster(Uint8Array.from([0,1,2,1,2,0,1,2])),tileSize:{width:2,height:1,paddingX:1,offsetX:1},material:{lighting:'unlit'},paletteMetadata:{swatchIds:['ink','clay','pool'],swatchLabels:{pool:'Blue'},lockedSwatches:['pool','ink'],ramps:[{id:'wet',swatches:['ink','pool']}]}};
// const scene=T.register({id:'hall',solids:[],tilesetDefaults:{tileSize:{width:1,height:1},texelsPerUnit:8}},'town',source);
// const pick=x=>({format:'ink-studio/tileset-selection',version:1,tileset:'town',x,y:0,width:2,height:2});
// const req={object:'wall',face:'a',selection:pick(1),origin:[1,2,3],brushScale:2,paint:{rotation:90}};
// const brush=F.prepare(scene,req),stamp=F.stamp(brush,'a',[1,2,3]);
// console.log(JSON.stringify(F.plan(scene,req)));
// console.log(JSON.stringify(F.extrusionUpdates({bindings:[{id:'tileset/a'}]},{mode:'brush',faces:[{face:'a'},{face:'b'}],source:brush.source,material:brush.material,createsMaterial:true})));
// const {row}=F.plan(scene,req),placed={...scene,topologyMeshes:{wall:row}};
// console.log(F.plan(placed,req).report.conflicts.map(v=>v.reason));
// const wrapped=F.planWrap(placed,{object:'wall',face:'a',wrap:{u:'repeat',repeats:[2,1]}});
// console.log(wrapped.report,[...F.activeWraps(wrapped.row.bindings,row.document.faces,new Map(row.materials.map(v=>[v.id,v])),T.prepare(scene.tilesets))]);
// console.log(F.sourceBindings(row,'town',source=>({...source,review:true})).changes, F.sameMaterial({a:1,b:2},{b:2,a:1}),F.sourceCorners({...stamp.binding,data:{...stamp.binding.data,uvCorners:[2,1,3]}},3));
// console.log(F.extrusionBrush(scene,row,{selection:pick(1),uvInset:{left:.5}}).pigmentUV);
//
fn obj(key:String,v:j.Json)->j.Json {return j.object([d.member(key,v)]);}
fn n(key:String,v:u32)->j.Member {return d.member(key,m.integer(v));}
fn scene()->j.Json {
    let source=j.object([n("version",1),n("width",4),n("height",2),m.text("encoding","indexed8"),m.text("data","AAECAQIAAQI="),
        d.member("palette",src.nums([1122867f64,16711680f64,11259375f64])),d.member("alpha",src.nums([0f64,192f64]))]);
    return j.object([m.text("id","hall"),d.member("solids",j.array([])),d.member("tilesetDefaults",obj("texelsPerUnit",m.integer(8))),d.member("tilesets",obj("town",source))]);
}
fn pick()->j.Json {return j.object([m.text("format","ink-studio/tileset-selection"),n("version",1),m.text("tileset","town"),n("x",1),n("y",0),n("width",2),n("height",2)]);}
fn request()->j.Json {
    return j.object([m.text("object","wall"),m.text("face","a"),d.member("selection",pick()),d.member("origin",src.nums([1f64,2f64,3f64])),
        n("brushScale",2),d.member("paint",obj("rotation",m.integer(90)))]);
}
fn test_placement()->Bool {
    let plan=faces.plan(scene(),request(),None);
    let report=d.get(plan.snapshot,"report");
    let row=d.get(plan.snapshot,"row");
    let doc=d.get(row,"document");
    let placed=m.set(scene(),"topologyMeshes",obj("wall",row));
    let repeated=faces.plan(placed,request(),None);
    let issues=f.values(d.get(repeated.snapshot,"report"),"conflicts");
    return plan.error=="" && d.get(report,"size")==src.pair(0.5f64,0.5f64) &&
        d.get(f.find(f.values(doc,"vertices"),"a/v2"),"position")==src.nums([1.5f64,2.5f64,3f64]) &&
        d.get(f.find(f.values(report,"corners"),"a/c0"),"uv")==src.pair(2f64/3f64,1f64) &&
        f.ids(f.values(row,"bindings"))==["tileset/a"] && f.ids(f.values(row,"materials"))==["tileset/town"] &&
        length(f.values(doc,"edges"))==4 && length(issues)==10 && !d.has(repeated.snapshot,"row") &&
        d.text(issues.at_or(0,j.null()),"reason")=="face-id-in-use" && d.text(issues.at_or(9,j.null()),"reason")=="corner-id-in-use";
}
fn placed()->j.Json {
    let row=d.get(faces.plan(scene(),request(),None).snapshot,"row");
    return m.set(scene(),"topologyMeshes",obj("wall",row));
}
fn wrapReq(value:j.Json)->j.Json {return j.object([m.text("object","wall"),m.text("face","a"),d.member("wrap",value)]);}
fn rule()->j.Json {return j.object([m.text("u","repeat"),d.member("repeats",src.pair(2f64,1f64))]);}
fn test_wrap()->Bool {
    let value=placed();
    let plan=wrap.planWrap(value,wrapReq(rule()));
    let report=d.get(plan.snapshot,"report");
    let row=d.get(plan.snapshot,"row");
    let bindings=f.values(row,"bindings");
    let polygons=f.values(d.get(row,"document"),"faces");
    let materials=f.values(row,"materials");
    let library=t.fromScene(value);
    let active=wrap.activeWraps(bindings,polygons,materials,library);
    return d.text(report,"geometryRevision")=="l3-1mjtwue-1r82m1u" && f.number(report,"meshTriangles")==2f64 &&
        d.get(d.get(active.snapshot,"a"),"rect")==pick() && d.text(d.get(d.get(active.snapshot,"a"),"rule"),"v")=="clamp" &&
        wrap.activeWraps(bindings.concat(bindings),polygons,materials,library).error=="A face needs one retained tileset wrap binding";
}
fn review(input:src.Binding)->Option<j.Json> {return Some(m.set(input.before,"review",j.boolean(true)));}
fn sourceBinding()->j.Json {
    let brush=faces.prepare(scene(),request(),None,None);
    let stamp=faces.stamp(brush,"a",[1f64,2f64,3f64],None);
    return d.get(stamp,"binding");
}
fn test_sources()->Bool {
    let binding=sourceBinding();
    let data=d.get(binding,"data");
    let slots=m.set(data,"uvCorners",src.nums([2f64,1f64,3f64]));
    let triangle=m.set(binding,"data",slots);
    return src.isSourceBinding(binding) && src.sourceCorners(triangle,3)==Some([2,1,3]) &&
        src.sourceCorners(m.set(triangle,"review",j.boolean(true)),3)==None && src.sourceCorners(binding,4)==Some([0,1,2,3]);
}
fn test_callback()->Bool {
    let binding=sourceBinding();
    let data=d.get(binding,"data");
    let row=obj("bindings",j.array([binding]));
    let changed=src.sourceBindings(row,"town",fn(input)=>review(input));
    let change=f.values(changed,"changes").at_or(0,j.null());
    let update=src.sourceBindings(row,"lost",fn(input)=>review(input));
    return src.sameMaterial(j.object([n("a",1),n("b",2)]),j.object([n("b",2),n("a",1)])) &&
        d.text(change,"face")=="a" && d.get(change,"before")==data && d.get(d.get(change,"after"),"review")==j.boolean(true) &&
        d.get(update,"changes")==j.array([]);
}
fn test_extrude()->Bool {
    let row=d.get(d.get(placed(),"topologyMeshes"),"wall");
    let brush=src.extrusionBrush(scene(),row,j.object([d.member("selection",pick()),d.member("uvInset",obj("left",j.number("0.5")))]),None);
    let side=j.object([m.text("mode","brush"),d.member("faces",j.array([obj("face",j.text("a")),obj("face",j.text("b"))])),
        d.member("source",d.get(brush.snapshot,"source")),m.text("material","tileset/town"),d.member("createsMaterial",j.boolean(true))]);
    let updates=src.extrusionUpdates(obj("bindings",d.get(row,"bindings")),side);
    return f.values(brush.snapshot,"pigmentUV").at_or(0,j.null())==src.pair(0.5f64,1f64) && d.get(brush.snapshot,"issues")==j.array([]) &&
        f.ids(f.values(updates,"addBindings"))==["tileset/a/2","tileset/b"] && d.get(updates,"materials")==d.get(row,"materials");
}
fn test_corners()->Bool {
    let brush=faces.prepare(scene(),request(),None,None);
    let ids=["v0","v1","v2"];
    let slots:Option<List<u32>>=Some([2,1,3]);
    let corners=faces.cornersFor(brush,"b",ids,slots);
    let triangle=faces.polygonStamp(brush,"b",ids,[],slots);
    let asset=d.get(d.get(scene(),"tilesets"),"town");
    let crop=src.cropSource(asset,pick(),None,None);
    return d.get(d.get(triangle,"polygon"),"corners")==j.array(corners) && src.sourceCorners(d.get(triangle,"binding"),3)==slots &&
        d.get(corners.at_or(0,j.null()),"uv")==src.pair(1f64/3f64,0f64) &&
        crop.pigmentUV.at_or(0,j.null())==src.pair(1f64/3f64,1f64);
}
fn test_retained()->Bool {
    let open=session.install(d.empty(4),scene(),j.object([]));
    let ready=session.selectRect(open,"town",pick());
    let added=faces.placeSelected(ready,m.set(request(),"selection",j.null()),None);
    let result=wrap.planWrap(links.snapshot(added),wrapReq(rule()));
    let wrapped=faces.commit(added,result);
    let saved=d.restoreSession(d.empty(4),d.exportSession(wrapped));
    let row=d.get(d.get(links.snapshot(saved),"topologyMeshes"),"wall");
    return saved.error=="" && row==d.get(result.snapshot,"row") && d.has(row,"bindings") && saved.current==wrapped.current &&
        d.undo(saved).current==added.current && d.undo(d.undo(saved)).current==ready.current && d.redo(d.undo(saved)).current==wrapped.current;
}
// const quad=stamp.polygon,original=[stamp.binding], before={id:'wall',faces:[quad]}, child=(id,slots)=>({id,sourceQuad:{mesh:'wall',face:'a',corners:quad.corners.map(c=>c.id)},material:quad.material,corners:slots.map(i=>quad.corners[i])}),after={...before,faces:[child('a',[0,1,2]),child('b',[0,2,3])]}, remapped=[{...stamp.binding,review:{reason:'split',candidates:['a','b']}}];
// const split=F.splitSources(original,remapped,before,after),corr={domains:{faces:{groups:[{status:'merged',from:['a','b'],to:['a']}]}}},rotated={...before,faces:[{...quad,corners:[...quad.corners.slice(1),quad.corners[0]]}]};
// const join=b=>F.joinSources(b,b,after,rotated,corr);
// const preview=F.previewMerges({document:after,bindings:split,materials:[{id:quad.material,texture:{tileset:'town'}}]},[{kind:'merge-tiles',keep:'a',removedFace:'b',discarded:[{kind:'material'}],before:after.faces,index:1}]);
// console.log(split.map(s=>[s.id,s.data.uvCorners]),join(split).map(s=>[s.id,s.data.paint]),join([split[0]]).map(s=>s.review),preview.coverage[0].bindings,[...preview.changed],stamp.binding);
fn quadStamp()->j.Json {
    let brush=faces.prepare(scene(),request(),None,None);
    return faces.stamp(brush,"a",[1f64,2f64,3f64],None);
}
fn mesh(polygons:List<j.Json>)->j.Json {return j.object([m.text("id","wall"),d.member("faces",j.array(polygons))]);}
fn child(quad:j.Json,id:String,order:List<u32>)->j.Json {
    let corners=f.values(quad,"corners");
    let source=j.object([m.text("mesh","wall"),m.text("face","a"),d.member("corners",m.strings(f.ids(corners)))]);
    return d.overlay(quad,[m.text("id",id),d.member("sourceQuad",source),d.member("corners",j.array(order.map(fn(i)=>corners.at_or(i,j.null()))))]);
}
fn triangles(quad:j.Json)->j.Json {return mesh([child(quad,"a",[0,1,2]),child(quad,"b",[0,2,3])]);}
fn split(stamp:j.Json,after:j.Json)->List<j.Json> {
    let binding=d.get(stamp,"binding");
    let review=j.object([m.text("reason","split"),d.member("candidates",m.strings(["a","b"]))]);
    return remap.splitSources([binding],[m.set(binding,"review",review)],mesh([d.get(stamp,"polygon")]),after);
}
fn test_split()->Bool {
    let stamp=quadStamp();
    let quad=d.get(stamp,"polygon");
    let parts=split(stamp,triangles(quad));
    let mismatch=mesh([child(quad,"a",[0,1,2]),m.set(child(quad,"b",[0,2,3]),"material",j.text("other"))]);
    let rejected=split(stamp,mismatch);
    return f.ids(parts)==["tileset/a","tileset/b"] && src.sourceCorners(parts.at_or(0,j.null()),3)==Some([0,1,2]) &&
        src.sourceCorners(parts.at_or(1,j.null()),3)==Some([0,2,3]) && length(rejected)==1 &&
        d.text(d.get(rejected.at_or(0,j.null()),"review"),"reason")=="split";
}
fn join(parts:List<j.Json>,quad:j.Json)->List<j.Json> {
    let corners=f.values(quad,"corners");
    let rotated=m.set(quad,"corners",j.array(corners.drop(1).concat([corners.at_or(0,j.null())])));
    let group=j.object([m.text("status","merged"),d.member("from",m.strings(["a","b"])),d.member("to",m.strings(["a"]))]);
    let correspondence=obj("domains",obj("faces",obj("groups",j.array([group]))));
    return remap.joinSources(parts,parts,triangles(quad),mesh([rotated]),correspondence);
}
fn test_join()->Bool {
    let stamp=quadStamp();
    let quad=d.get(stamp,"polygon");
    let parts=split(stamp,triangles(quad));
    let joined=join(parts,quad);
    let data=d.get(joined.at_or(0,j.null()),"data");
    let failed=join([parts.at_or(0,j.null())],quad);
    return f.ids(joined)==["tileset/a"] && !d.has(data,"uvCorners") && f.number(d.get(data,"paint"),"rotation")==180f64 &&
        d.text(d.get(failed.at_or(0,j.null()),"review"),"reason")=="joined-tileset-sources-need-review";
}
fn test_preview()->Bool {
    let stamp=quadStamp();
    let doc=triangles(d.get(stamp,"polygon"));
    let parts=split(stamp,doc);
    let material=src.materialRow("tileset/town",d.get(d.get(stamp,"binding"),"data"));
    let row=j.object([d.member("document",doc),d.member("bindings",j.array(parts)),d.member("materials",j.array([material]))]);
    let step=j.object([m.text("kind","merge-tiles"),m.text("keep","a"),m.text("removedFace","b"),n("index",1),d.member("before",d.get(doc,"faces")),
        d.member("discarded",j.array([obj("kind",j.text("material"))]))]);
    let result=remap.previewMerges(row,[step]);
    let report=result.coverage.at_or(0,j.null());
    return result.changed==["tileset/a","tileset/b"] && d.text(f.values(report,"before").at_or(0,j.null()),"tileset")=="town" &&
        f.values(report,"bindings").map(fn(v)=>d.text(v,"status"))==["needs-review","needs-review"] &&
        remap.previewMerges(row,[m.set(step,"discarded",j.array([]))]).changed==[];
}
// const doc=C.create(scene,{id:'floor',entries:[{id:'wet',weight:1,selection:pick(1)}],orientations:[{rotation:90}]});
// const chosen=C.sample(scene,doc,{key:'north',seed:-9});
// console.log(F.plan(scene,{selection:chosen.selection,object:'wall',face:'a'}).row.bindings[0]);
fn test_seeded_placement()->Bool {
    let open=session.install(d.empty(4),scene(),j.object([]));
    let entry=j.object([m.text("id","wet"),n("weight",1),d.member("selection",pick())]);
    let requestDoc=j.object([m.text("id","floor"),d.member("entries",j.array([entry])),d.member("orientations",j.array([obj("rotation",j.number("90"))]))]);
    let ready=session.saveCollection(open,requestDoc);
    let selected=session.selectWeighted(ready,-9f64,"north");
    let rejected=faces.placeSelected(selected,request(),None);
    let added=faces.placeSelected(selected,j.object([m.text("object","wall"),m.text("face","a")]),None);
    let row=d.get(d.get(links.snapshot(added),"topologyMeshes"),"wall");
    let data=d.get(f.find(f.values(row,"bindings"),"tileset/a"),"data");
    let choice=j.object([m.text("collection","floor"),m.text("entry","wet"),d.member("seed",j.number("-9")),m.text("key","north")]);
    return rejected.error=="Use the recorded paint orientation with a seeded collection pick" && rejected.current==selected.current &&
        d.get(data,"selection")==pick() && src.sameMaterial(d.get(data,"collectionChoice"),choice) && f.number(d.get(data,"paint"),"rotation")==90f64;
}
