module AuthorPlanes;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_families.ink" as f;
import "../src/portauthor_tile_palette.ink" as m;
import "../src/portauthor_tile_sources.ink" as src;
import "../src/portauthor_planes.ink" as planes;
import "../src/portauthor_plane_edges.ink" as edges;

// Run from Studio via node on stdin, reading the original Git objects in memory.
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const src=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/'+n+'.js'],{encoding:'utf8'});
// const cache={};function lib(path){const id=path.replace(/^\.\//,'').replace(/\.js$/,''); if(!cache[id]){const m=cache[id]={exports:{}}; Function('require','module',src(id))(lib,m)}return cache[id].exports}
// const A=Function('TilesetSelection','PixelPalette','SpriteSurface','DrawingPrimitives','TargetSelectors','MaterialUV','CameraLens','const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),...['p00-procedural','p23-authoring-document','p23-construction-plane','p01-procedural-surfaces','p02-procedural-mesh','p04-profile-triangulation','p04a-mesh-topology','p04d-topology-selection','p23-tilesets','p23-tileset-collections','p23-tileset-faces'].map(read)].join('\n')+'\nreturn {...KIT.authoring,top:KIT.meshTopology}')(...['tileset-selection','pixel-palette','sprite-surface','drawing-primitives','target-selectors','material-uv','camera-lens'].map(lib));
// const T=A.tilesets,C=A.tilesetCollections,F=A.tilesetFaces;
// const source={version:1,width:4,height:2,encoding:'indexed8',palette:[0x112233,0xff0000,0xabcdef],alpha:[0,192],data:T.encodeRaster(Uint8Array.from([0,1,2,1,2,0,1,2])),tileSize:{width:2,height:1,paddingX:1,offsetX:1},material:{lighting:'unlit'},paletteMetadata:{swatchIds:['ink','clay','pool'],swatchLabels:{pool:'Blue'},lockedSwatches:['pool','ink'],ramps:[{id:'wet',swatches:['ink','pool']}]}};
// const scene=T.register({id:'hall',solids:[],tilesetDefaults:{tileSize:{width:1,height:1},texelsPerUnit:8}},'town',source);
// const pick=x=>({format:'ink-studio/tileset-selection',version:1,tileset:'town',x,y:0,width:2,height:2});
// const req={object:'wall',face:'a',selection:pick(1),origin:[1,2,3],brushScale:2,paint:{rotation:90}};
// const brush=F.prepare(scene,req),stamp=F.stamp(brush,'a',[1,2,3]);
// const {row}=F.plan(scene,req),s={...scene,topologyMeshes:{wall:row}},P=A.constructionPlane;
// const edge=row.document.edges[0], tilt=P.tilt(s,{object:'wall',edge:edge.id,degrees:90,at:.25}), tilted={...s,constructionPlane:tilt.plane};
// console.log(edge,tilt,P.pick({}, {eye:[4,0,0],right:[0,0,-1],up:[0,1,0],back:[1,0,0]}),P.gridPreset(scene,{kind:'brick',tileset:'town'}));
// for(const kind of ['average','bounds'])console.log(P.originTarget(s,{kind,object:'wall',selection:A.top.select(A.top.create(row.document),{domain:'vertices',ids:['a/v0','a/v1','a/v2']})}));
// console.log(P.snapOrigin(tilted,{kind:'vertex',object:'wall',vertex:edge.vertices[1]}));
fn obj(key:String,v:j.Json)->j.Json {return j.object([d.member(key,v)]);}
// Original geometry from console.log(JSON.stringify(row.document)) above.
fn vertex(i:String,x:f64,y:f64)->j.Json {
    return j.object([m.text("id",string_concat("a/v",i)),d.member("position",src.nums([x,y,3f64]))]);
}
fn corner(i:String,u:f64,v:f64)->j.Json {
    return j.object([m.text("id",string_concat("a/c",i)),m.text("vertex",string_concat("a/v",i)),d.member("uv",src.pair(u/3f64,v))]);
}
fn wall()->j.Json {
    let vertices=[vertex("0",1f64,2f64),vertex("1",1.5f64,2f64),vertex("2",1.5f64,2.5f64),vertex("3",1f64,2.5f64)];
    let corners=[corner("0",2f64,1f64),corner("1",2f64,0f64),corner("2",1f64,0f64),corner("3",1f64,1f64)];
    let polygon=j.object([m.text("id","a"),m.text("material","tileset/town"),d.member("corners",j.array(corners))]);
    let raw=j.object([m.text("id","wall"),d.member("vertices",j.array(vertices)),d.member("faces",j.array([polygon]))]);
    return obj("topologyMeshes",obj("wall",obj("document",raw)));
}
fn n(key:String,v:u32)->j.Member {return d.member(key,m.integer(v));}
fn options()->j.Json {return j.object([m.text("object","wall"),m.text("edge","edge/[\"a/v0\",\"a/v1\"]"),n("degrees",90),d.member("at",j.number("0.25"))]);}
fn plane(v:d.View)->j.Json {return d.get(v.snapshot,"plane");}
fn test_edge()->Bool {
    let sceneDoc=wall();
    let tilted=edges.tilt(sceneDoc,options());
    let next=m.set(sceneDoc,"constructionPlane",plane(tilted));
    let resolved=edges.forScene(next);
    let changed=edges.tilt(next,obj("from",j.text("a/v1")));
    return tilted.error=="" && resolved==tilted && f.vector(plane(tilted),"origin")==[1.125f64,2f64,3f64] &&
        f.vector(plane(tilted),"up").at_or(2,0f64)==1f64 && f.vector(plane(changed),"origin")==[1.375f64,2f64,3f64] &&
        planes.resolve(m.set(plane(tilted),"lock",j.text("z"))).error=="Choose an axis lock or an edge anchor";
}
fn target(kind:String,revision:String)->j.Json {
    let saved=j.object([m.text("format","ink-studio/mesh-selection"),n("version",1),m.text("mesh","wall"),m.text("revision",revision),
        m.text("domain","vertices"),d.member("ids",m.strings(["a/v0","a/v1","a/v2"]))]);
    return j.object([m.text("kind",kind),m.text("object","wall"),d.member("selection",saved)]);
}
fn test_target()->Bool {
    let sceneDoc=wall();
    let average=edges.originTarget(sceneDoc,target("average","l3-1mjtwue-1r82m1u"));
    let bounds=edges.originTarget(sceneDoc,target("bounds","l3-1mjtwue-1r82m1u"));
    return f.vector(average.snapshot,"target")==[1.3333333333333333f64,2.1666666666666665f64,3f64] &&
        f.vector(bounds.snapshot,"target")==[1.25f64,2.25f64,3f64] && f.number(bounds.snapshot,"count")==3f64 &&
        edges.originTarget(sceneDoc,target("average","old")).error=="Use a saved selection for the same topology revision and domain";
}
fn test_snap()->Bool {
    let base=wall();
    let next=m.set(base,"constructionPlane",plane(edges.tilt(base,options())));
    let vertex=j.object([m.text("kind","vertex"),m.text("object","wall"),m.text("vertex","a/v1")]);
    let snapped=edges.snapOrigin(next,vertex,false);
    let missing=m.set(next,"topologyMeshes",j.object([]));
    let off=obj("target",src.nums([1f64,4f64,5f64]));
    let detached=edges.snapTo(missing,off,true);
    return f.number(d.get(plane(snapped),"edgeAnchor"),"at")==1f64 && f.vector(plane(snapped),"origin")==[1.5f64,2f64,3f64] &&
        edges.snapTo(next,off,false).error=="Detach the edge anchor to snap the origin off the anchored edge" &&
        edges.snapTo(missing,off,false).error=="Construction plane mesh wall is unavailable" &&
        !d.has(plane(detached),"edgeAnchor") && d.get(plane(detached),"origin")==d.get(off,"target");
}
