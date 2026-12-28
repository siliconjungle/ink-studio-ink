module Studio.AuthorTilesets;
import "../src/portauthor_tile_session.ink" as session;
import "../src/portauthor_scene_links.ink" as links;
import "../src/portauthor_tile_collections.ink" as c;
import "../src/portauthor_tilesets.ink" as t;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_families.ink" as f;
import "../src/portauthor_tile_images.ink" as img;
import "../src/portauthor_tile_palette.ink" as m;
// Pinned Node probe from Studio
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const src=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/'+n+'.js'],{encoding:'utf8'});
// const cache={};function lib(path){const id=path.replace(/^\.\//,'').replace(/\.js$/,''); if(!cache[id]){const m=cache[id]={exports:{}}; Function('require','module',src(id))(lib,m)}return cache[id].exports}
// const A=Function('TilesetSelection','PixelPalette','SpriteSurface','DrawingPrimitives','const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),...['p00-procedural','p23-authoring-document','p23-tilesets','p23-tileset-collections','p23-tileset-faces'].map(read)].join('\n')+'\nreturn KIT.authoring')(...['tileset-selection','pixel-palette','sprite-surface','drawing-primitives'].map(lib));
// const T=A.tilesets,C=A.tilesetCollections,F=A.tilesetFaces;
// const source={version:1,width:4,height:2,encoding:'indexed8',palette:[0x112233,0xff0000,0xabcdef],alpha:[0,192],data:T.encodeRaster(Uint8Array.from([0,1,2,1,2,0,1,2])),tileSize:{width:2,height:1,paddingX:1,offsetX:1},material:{lighting:'unlit'},paletteMetadata:{swatchIds:['ink','clay','pool'],swatchLabels:{pool:'Blue'},lockedSwatches:['pool','ink'],ramps:[{id:'wet',swatches:['ink','pool']}]}};
// const scene=T.register({id:'hall',solids:[],tilesetDefaults:{tileSize:{width:1,height:1},texelsPerUnit:8}},'town',source);
// const pick=x=>({format:'ink-studio/tileset-selection',version:1,tileset:'town',x,y:0,width:2,height:2});
// const prepared=T.prepare(scene.tilesets,scene.tilesetDefaults),pal=T.namedPalette(source);
// console.log(JSON.stringify(scene),JSON.stringify(pal),T.paletteMetadata(pal),T.appendSwatch(source.paletteMetadata,'ink'));
// console.log([...prepared.resolve({tileset:'town'}).pixels],T.blank({width:2,height:1,background:'#11223344'}));
// console.log(JSON.stringify(T.extract(scene,'town','door',pick(1)).tilesets.door),JSON.stringify(T.gridPatch(scene,'town',{width:1,height:2})),T.scalePatch(scene,null));
// for(const fn of [()=>T.register(scene,'town',{...source,data:'AAAAAAAAAAA='}),()=>T.register(scene,'town',{...source,tileSize:{width:1,height:1}}),()=>T.gridPatch(scene,'town',{width:5,height:1}),()=>T.prepare({town:{...source,data:'AwAAAAAAAAA='}}),()=>T.dimensions(0,3),()=>T.positiveScale(0,'Scale')])try{fn()}catch(e){console.log(e.message)}
// const request={id:'floor',entries:[{id:'wet',weight:3,selection:pick(1)},{id:'trim',weight:0,selection:pick(2)},{id:'dry',weight:1,selection:pick(0)}],sequence:['wet','trim','dry'],orientations:[{},{rotation:90},{flipX:true}]};
// const doc=C.create(scene,request);
// const at=C.prepareWeighted(scene,doc,{seed:-9}),seq=C.prepareSequence(scene,doc,{seed:42});
// console.log(doc.entries.map(v=>v.id),C.inspect(scene,doc).entries.map(v=>v.probability),seq.length);
// for(const key of ['a','north','é"🌲','b']) console.log(key,at.at(key).id,at.at(key).paint);
// console.log(JSON.stringify(C.play(scene,doc,{step:7,seed:42})),JSON.stringify(C.sample(scene,doc,{seed:-9,key:'north'})));
// for(const fn of [()=>C.create(scene,{...request,orientations:[{rotation:180},{flipX:true,flipY:true}]}),()=>C.sample(scene,doc,{seed:1,key:' '}),()=>seq.at(-1),()=>C.prepareSequence(scene,doc)])try{fn()}catch(e){console.log(e.message)}
fn obj(key:String,value:j.Json)->j.Json {return j.object([d.member(key,value)]);}
fn n(key:String,value:u32)->j.Member {return d.member(key,m.integer(value));}
fn size(w:u32,h:u32)->j.Json {return j.object([n("width",w),n("height",h)]);}
fn metadata()->j.Json {
    let ramp=j.object([m.text("id","wet"),d.member("swatches",m.strings(["ink","pool"]))]);
    return j.object([d.member("swatchIds",m.strings(["ink","clay","pool"])),d.member("swatchLabels",obj("pool",j.text("Blue"))),
        d.member("lockedSwatches",m.strings(["pool","ink"])),d.member("ramps",j.array([ramp]))]);
}
fn source()->j.Json {
    let grid=d.overlay(size(2,1),[n("paddingX",1),n("offsetX",1)]);
    return j.object([n("version",1),n("width",4),n("height",2),m.text("encoding","indexed8"),
        d.member("palette",j.array([m.integer(1122867),m.integer(16711680),m.integer(11259375)])),
        d.member("alpha",j.array([m.integer(0),m.integer(192)])),m.text("data","AAECAQIAAQI="),d.member("tileSize",grid),
        d.member("material",obj("lighting",j.text("unlit"))),d.member("paletteMetadata",metadata())]);
}
fn test_palette()->Bool {
    let palette=m.namedPalette(source()).snapshot;
    let normalized=m.paletteMetadata(palette);
    let blue=f.find(f.values(palette,"swatches"),"pool");
    let added=m.appendSwatch(metadata(),Some("ink"));
    return d.text(blue,"label")=="Blue" && d.text(blue,"color")=="#abcdef" && d.get(blue,"locked")==j.boolean(true) &&
        normalized==m.set(metadata(),"lockedSwatches",m.strings(["ink","pool"])) &&
        d.get(added,"swatchIds")==m.strings(["ink","clay","pool","ink-2"]) && d.get(added,"ramps")==d.get(metadata(),"ramps");
}
fn test_raster()->Bool {
    let created=img.blank(m.set(size(2,1),"background",j.text("#11223344")));
    let invalid=img.image(m.set(source(),"data",j.text("AwAAAAAAAAA=")));
    return img.validId("town-2") && !img.validId("constructor") && !img.validId("Bad") &&
        img.dimensions(0f64,3f64)=="Tileset images need dimensions from 1 to 2048 texels per side" &&
        img.positiveScale(0f64,"Scale").fold(fn(v)=>false,fn(e)=>e=="Scale must be a finite positive number") &&
        img.encodeRaster([0,1,2,1,2,0,1,2])=="AAECAQIAAQI=" && d.text(created.snapshot,"data")=="ESIzRBEiM0Q=" &&
        img.decode(created.snapshot).pixels==[17,34,51,68,17,34,51,68] && invalid.error=="Tileset image uses an index outside its palette";
}
fn base()->j.Json {
    let defaults=j.object([d.member("tileSize",size(1,1)),n("texelsPerUnit",8)]);
    return j.object([m.text("id","hall"),d.member("solids",j.array([])),d.member("tilesetDefaults",defaults)]);
}
fn scene()->j.Json {return t.register(base(),"town",source()).snapshot;}
fn pick(x:u32)->j.Json {return j.object([m.text("format","ink-studio/tileset-selection"),n("version",1),m.text("tileset","town"),n("x",x),n("y",0),n("width",2),n("height",2)]);}
fn test_sources()->Bool {
    let doc=scene();
    let named=d.get(doc,"tilesets");
    let library=t.prepare(named,d.get(doc,"tilesetDefaults"));
    let raster=t.resolve(library,obj("tileset",j.text("town")));
    let door=t.extract(doc,"town","door",pick(1));
    let crop=d.get(d.get(door.snapshot,"tilesets"),"door");
    return raster.fold(fn(r)=>r.pixels==[17,34,51,0,255,0,0,192,171,205,239,255,255,0,0,192,171,205,239,255,17,34,51,0,255,0,0,192,171,205,239,255],fn(unit)=>false) &&
        d.text(crop,"data")=="AQIAAQ==" && d.get(crop,"tileSize")==size(2,2) &&
        d.get(crop,"paletteMetadata")==d.get(d.get(named,"town"),"paletteMetadata") && d.text(d.get(crop,"material"),"alphaMode")=="mask" &&
        t.register(doc,"town",source()).snapshot==doc &&
        t.register(doc,"town",m.set(source(),"alpha",j.array([j.number("0.0"),j.number("192.0")]))).snapshot==doc &&
        t.register(doc,"town",m.set(source(),"data",j.text("AAAAAAAAAAA="))).error=="A different image is already registered as tileset town" &&
        t.register(doc,"town",m.set(source(),"tileSize",size(1,1))).error=="Edit the registered tile grid for town separately";
}
fn test_grid()->Bool {
    let doc=scene();
    let result=t.gridPatch(doc,Some("town"),size(1,2));
    let row=d.get(d.get(d.get(result.snapshot,"patch"),"tilesets"),"town");
    let grid=d.get(result.snapshot,"grid");
    let scale=t.scalePatch(doc,j.null());
    return d.text(grid,"source")=="override" && d.get(grid,"tileSize")==size(1,2) &&
        d.get(row,"tileSize")==j.object([n("paddingX",0),n("offsetX",0),n("width",1),n("height",2)]) &&
        t.gridPatch(doc,Some("town"),size(5,1)).error=="Tile size must fit tileset town" &&
        d.get(scale.snapshot,"tilesetDefaults")==j.object([d.member("tileSize",size(1,1)),d.member("texelsPerUnit",j.null())]);
}
fn entry(id:String,weight:u32,x:u32)->j.Json {return j.object([m.text("id",id),n("weight",weight),d.member("selection",pick(x))]);}
fn request()->j.Json {
    let entries=j.array([entry("wet",3,1),entry("trim",0,2),entry("dry",1,0)]);
    let paints=j.array([j.object([]),obj("rotation",j.number("90")),obj("flipX",j.boolean(true))]);
    return j.object([m.text("id","floor"),d.member("entries",entries),d.member("sequence",m.strings(["wet","trim","dry"])),d.member("orientations",paints)]);
}
fn test_collection()->Bool {
    let doc=scene();
    let value=c.create(doc,request()).snapshot;
    let report=c.inspect(doc,value);
    let duplicate=j.array([obj("rotation",j.number("180")),j.object([d.member("flipX",j.boolean(true)),d.member("flipY",j.boolean(true))])]);
    return f.ids(f.values(value,"entries"))==["dry","trim","wet"] && f.values(report.snapshot,"entries").map(fn(row)=>f.number(row,"probability"))==[0.25f64,0f64,0.75f64] &&
        c.create(doc,m.set(request(),"orientations",duplicate)).error=="Collection orientations must have distinct paint transforms";
}
fn test_sampling()->Bool {
    let doc=scene();
    let value=c.create(doc,request()).snapshot;
    let sampler=c.prepareWeighted(doc,value,-9f64);
    let result=c.sample(doc,value,-9f64,"north").snapshot;
    let choice=d.get(d.get(result,"selection"),"collectionChoice");
    let unicode=c.weightedAt(sampler,"é\"🌲").snapshot;
    return d.text(result,"id")=="dry" && f.number(result,"probability")==0.25f64 && f.number(d.get(result,"paint"),"rotation")==90f64 &&
        d.text(choice,"key")=="north" && d.text(choice,"entry")=="dry" && f.number(choice,"seed")==-9f64 &&
        d.text(unicode,"id")=="wet" && f.number(d.get(unicode,"paint"),"rotation")==90f64 &&
        d.get(d.get(c.weightedAt(sampler,"b").snapshot,"paint"),"flipX")==j.boolean(true) &&
        c.weightedAt(sampler," ").error=="Sampling a tile collection needs a nonempty key";
}
fn test_sequence()->Bool {
    let doc=scene();
    let value=c.create(doc,request()).snapshot;
    let sampler=c.prepareSequence(doc,value,Some(42f64));
    let result=c.play(doc,value,Some(7f64),Some(42f64)).snapshot;
    let choice=d.get(d.get(result,"selection"),"collectionChoice");
    return length(sampler.entries)==3 && d.text(result,"id")=="trim" && f.number(result,"weight")==0f64 &&
        f.number(choice,"step")==7f64 && f.number(choice,"sequenceIndex")==1f64 && d.get(result,"paint")==c.paintOrientation(j.object([])).snapshot &&
        c.sequenceAt(sampler,-1f64).error=="A tile sequence step must be a nonnegative safe integer" &&
        c.prepareSequence(doc,value,None).error=="Playing tile orientations needs a safe integer seed";
}
fn setup()->d.Editor {
    let open=session.install(d.empty(4),base(),j.object([]));
    let draft=d.begin(open,"Register and choose");
    let added=t.commit(draft,t.register(links.snapshot(draft),"town",source()),"");
    let ready=session.saveCollection(added,request());
    return ready;
}
fn test_history()->Bool {
    let pending=setup();
    let weighted=session.selectWeighted(pending,-9f64,"north");
    let current=d.commit(weighted);
    let chosen=session.selectStep(current,7f64,Some(42f64));
    let restored=d.restoreSession(d.empty(4),d.exportSession(chosen));
    let undo=d.undo(restored);
    let prior=d.undo(undo);
    return restored.error=="" && restored.current==chosen.current && links.snapshot(restored)==scene() &&
        session.collection(restored)==c.create(scene(),request()).snapshot &&
        d.text(d.get(session.selection(restored),"collectionChoice"),"entry")=="trim" &&
        d.text(d.get(session.selection(undo),"collectionChoice"),"entry")=="dry" &&
        links.snapshot(prior)==base() && session.collection(prior)==j.null() && d.redo(d.redo(prior)).current==chosen.current;
}
fn test_edits()->Bool {
    let initial=d.commit(setup());
    let rect=session.selectRect(initial,"town",pick(1));
    let changed=t.commit(rect,t.gridPatch(links.snapshot(rect),Some("town"),size(1,2)),"Grid");
    let scaled=t.commit(changed,t.scalePatch(links.snapshot(changed),m.integer(12)),"Density");
    let restored=d.restoreSession(d.empty(4),d.exportSession(scaled));
    let library=t.fromScene(links.snapshot(restored));
    return session.selection(rect)==pick(1) && library.texelsPerUnit==m.integer(12) &&
        d.get(t.grid(library,Some("town")).snapshot,"tileSize")==size(1,2) &&
        d.undo(d.undo(restored)).current==rect.current && session.selectRect(rect,"missing",pick(1)).current==rect.current &&
        session.selectStep(rect,-1f64,None).error!="";
}
