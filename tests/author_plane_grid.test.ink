module AuthorPlaneGrid;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_families.ink" as f;
import "../src/portauthor_tile_palette.ink" as m;
import "../src/portauthor_tile_sources.ink" as src;
import "../src/portauthor_prefabs.ink" as pref;
import "../src/portauthor_planes.ink" as planes;

// Use the pinned Node setup in author_planes.test.ink for the wall and camera traces.
fn obj(key:String,v:j.Json)->j.Json {return j.object([d.member(key,v)]);}
fn n(key:String,v:u32)->j.Member {return d.member(key,m.integer(v));}
fn scene()->j.Json {
    let size=j.object([n("width",2),n("height",1),n("paddingX",1),n("offsetX",1)]);
    let source=j.object([n("version",1),n("width",4),n("height",2),m.text("encoding","indexed8"),m.text("data","AAECAQIAAQI="),
        d.member("palette",src.nums([1122867f64,16711680f64,11259375f64])),d.member("tileSize",size)]);
    return j.object([m.text("id","hall"),d.member("solids",j.array([])),d.member("tilesetDefaults",obj("texelsPerUnit",m.integer(8))),d.member("tilesets",obj("town",source))]);
}
fn plane(v:d.View)->j.Json {return d.get(v.snapshot,"plane");}
fn test_camera()->Bool {
    let cam=pref.Camera{eye:[4f64,0f64,0f64],right:[0f64,0f64,-1f64],up:[0f64,1f64,0f64],back:[1f64,0f64,0f64]};
    let result=planes.pick(j.object([]),cam,j.object([]));
    let kept=planes.pick(plane(result),cam,obj("lock",j.text("x")));
    let bad=planes.resolve(obj("grid",j.array([m.integer(2)])));
    return d.text(result.snapshot,"axis")=="x" && d.get(result.snapshot,"kept")==j.boolean(false) &&
        planes.axes(result)==[cam.right,cam.up,cam.back] && d.get(kept.snapshot,"kept")==j.boolean(true) &&
        bad.error=="Construction plane grid needs a positive interval or two positive intervals";
}
fn test_grid()->Bool {
    let brick=planes.gridPreset(scene(),j.object([m.text("kind","brick"),m.text("tileset","town")]),Some(32f64));
    let texel=planes.gridPreset(j.object([]),obj("kind",j.text("texel")),Some(4f64));
    let standard=planes.gridPreset(scene(),obj("kind",j.text("module")),None);
    return f.vector(brick.snapshot,"grid")==[0.25f64,0.125f64] && f.number(brick.snapshot,"texelsPerUnit")==8f64 &&
        f.number(texel.snapshot,"grid")==0.25f64 && f.number(standard.snapshot,"grid")==1f64;
}
// Direct instance origin probe via Node from Studio
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const src=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/'+n+'.js'],{encoding:'utf8'});
// const cache={};function lib(path){const id=path.replace(/^\.\//,'').replace(/\.js$/,''); if(!cache[id]){const m=cache[id]={exports:{}}; Function('require','module',src(id))(lib,m)}return cache[id].exports}
// const A=Function('CameraLens','TargetSelectors','const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),...['p00-procedural','p23-authoring-document','pu0-world-data','kc-data','p04e-component-transforms','p04ez-mesh-pivot','p23-procedural-parts','p23-construction-plane','p23-object-points','p23-custom-properties','p02-quaternion','p24-live-scene-graph','p23-scene-prefabs','p23-scene-instances','p23-prefab-billboards','p23-scene-layers','p23-tilesets','p23-tileset-faces'].map(read)].join('\n')+'\nreturn KIT.authoring')(lib('camera-lens'),lib('target-selectors'));
// const S=A.scenePrefabs,L=A.sceneLayers,B=A.prefabBillboards;
// const instances={lamp:{prefab:'post',parent:'hall',transform:{translation:[1,0,0]}},hall:{prefab:'post',transform:{translation:[3,0,0]}},east:{mirror:{source:'lamp',plane:{origin:[1,0,0],normal:[2,0,0]}}},sign:{prefab:'post',parent:'hall'}};
// const scene={id:'town',prefabs:{post:{revision:1,solids:{pole:{type:'box'}}}},instances,sceneLayers:{layers:{yard:{parent:'outside'},outside:{visible:false}},members:{hall:'yard',sign:null}}};
// const P=A.constructionPlane;
// for(const instance of ['lamp','east','arch'])console.log(P.originTarget({...scene,assetParts:{arch:{transform:{position:[1,4,2]}}}},{kind:'instance',instance}));
fn lamp(x:u32)->j.Json {
    let t=obj("translation",src.nums([f64_from_u32(x),0f64,0f64]));
    return j.object([m.text("prefab","post"),d.member("transform",t)]);
}
fn instance(id:String)->j.Json {return j.object([m.text("kind","instance"),m.text("instance",id)]);}
fn test_instance()->Bool {
    let plane=j.object([d.member("origin",src.nums([1f64,0f64,0f64])),d.member("normal",src.nums([2f64,0f64,0f64]))]);
    let mirror=obj("mirror",j.object([m.text("source","lamp"),d.member("plane",plane)]));
    let rows=j.object([d.member("lamp",m.set(lamp(1),"parent",j.text("hall"))),d.member("hall",lamp(3)),d.member("east",mirror)]);
    let arch=obj("transform",obj("position",src.nums([1f64,4f64,2f64])));
    let doc=j.object([d.member("instances",rows),d.member("assetParts",obj("arch",arch))]);
    return f.vector(planes.instanceOrigin(doc,instance("lamp")).snapshot,"target")==[4f64,0f64,0f64] &&
        f.vector(planes.instanceOrigin(doc,instance("east")).snapshot,"target")==[-2f64,0f64,0f64] &&
        f.vector(planes.instanceOrigin(doc,instance("arch")).snapshot,"target")==[1f64,4f64,2f64];
}
