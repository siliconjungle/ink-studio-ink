module StudioAuthorTilesets;
import "portauthor_packs.ink" as packs;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_properties.ink" as props;
import "portauthor_references.ink" as a;
import "portauthor_tile_images.ink" as img;
import "portauthor_tile_palette.ink" as m;
import "portauthor_sheets.ink" as sheets;
import "portauthor_assets.ink" as assets;
import "portauthor_archive.ink" as archive;
import "portauthor_scene_links.ink" as links;

record Library {sources:j.Json,defaultSize:j.Json,texelsPerUnit:j.Json,error:String,}
fn fail(msg:String)->Library {return Library{sources:j.object([]),defaultSize:j.null(),texelsPerUnit:j.null(),error:msg};}
fn offset(size:j.Json,key:String)->f64 {return if d.has(size,key) {f.number(size,key)} else {0f64};}
fn fits(asset:j.Json,size:j.Json)->Bool {
    if size==j.null() {return true;}
    let grid=sheets.Shape_gridFits_0{width:f.number(asset,"width"),height:f.number(asset,"height")};
    return sheets.gridFits(grid,sheets.Shape_gridFits_1{x:offset(size,"offsetX"),y:offset(size,"offsetY"),width:f.number(size,"width"),height:f.number(size,"height")});
}
fn prepareRow(row:j.Member,size:j.Json)->d.View {
    if !img.validId(row.key) {return f.fail(string_concat("Invalid tileset ID ",row.key));}
    let result=img.image(row.value);
    if result.error!="" {return result;}
    if !fits(result.snapshot,m.defaults(result.snapshot,"tileSize",size)) {return f.fail(string_concat("Tile size must fit tileset ",row.key));}
    return result;
}
pub fn prepare(sources:j.Json,defaults:j.Json)->Library {
    if !d.object(sources) {return fail("Scene tilesets need a map of image sources");}
    if !a.only(defaults,["tileSize","texelsPerUnit"]) {return fail("Scene tilesetDefaults accepts tileSize and texelsPerUnit");}
    let size=img.tileSize(d.get(defaults,"tileSize"));
    if size.error!="" {return fail(size.error);}
    let density=d.get(defaults,"texelsPerUnit");
    if density!=j.null() && img.positiveScale(d.number(density),"Texels per unit").fold(fn(v)=>false,fn(e)=>true) {
        return fail("Texels per unit must be a finite positive number");
    }
    var output:Buffer<j.Member>=Buffer.empty();
    var error:String="";
    for row in d.fields(sources) {
        if error=="" {
            let value=prepareRow(row,size.snapshot);
            error=value.error;
            output=output.push(d.member(row.key,value.snapshot));
        }
    }
    if error!="" {return fail(error);}
    return Library{sources:j.object(output.freeze()),defaultSize:size.snapshot,texelsPerUnit:density,error:""};
}
pub fn fromScene(scene:j.Json)->Library {return prepare(props.mapAt(scene,"tilesets"),props.mapAt(scene,"tilesetDefaults"));}
pub fn source(library:Library,key:String)->d.View {
    if library.error!="" {return f.fail(library.error);}
    if !d.has(library.sources,key) {return f.fail(string_concat("Unknown tileset ",key));}
    return f.ok(d.get(library.sources,key));
}
pub fn grid(library:Library,key:Option<String>)->d.View {
    if library.error!="" {return f.fail(library.error);}
    let row=key.fold(fn(id)=>source(library,id),fn(unit)=>f.ok(j.null()));
    if row.error!="" {return row;}
    let size=m.defaults(row.snapshot,"tileSize",library.defaultSize);
    let origin=if d.has(row.snapshot,"tileSize") {"override"} else {if size==j.null() {"unset"} else {"default"}};
    return f.ok(j.object([d.member("tileSize",size),m.text("source",origin)]));
}
pub fn resolve(library:Library,texture:j.Json)->Option<img.Raster> {
    if !d.has(texture,"tileset") {return None;}
    let key=d.text(texture,"tileset");
    let result=if img.validId(key) && a.only(texture,["tileset"]) {source(library,key)} else {f.fail("A tileset texture needs a single tileset ID")};
    if result.error!="" {return Some(img.Raster{width:0,height:0,pixels:[],error:result.error});}
    return Some(img.decode(result.snapshot));
}
fn check(scene:j.Json)->String {
    return if a.string(d.get(scene,"id")) && a.array(d.get(scene,"solids")) {""} else {"A tileset needs a retained scene with an ID and solids"};
}
fn core(row:j.Json)->j.Json {return j.object(d.fields(row).filter(fn(q)=>q.key!="tileSize" && q.key!="material"));}
fn compare(scene:j.Json,key:String,raw:j.Json)->d.View {
    let before=source(fromScene(scene),key);
    if before.error!="" {return before;}
    let next=img.image(raw);
    if next.error!="" {return next;}
    if !packs.equal(core(before.snapshot),core(next.snapshot)) {return f.fail(string_concat("A different image is already registered as tileset ",key));}
    if d.has(next.snapshot,"tileSize") && !packs.equal(d.get(next.snapshot,"tileSize"),d.get(before.snapshot,"tileSize")) {
        return f.fail(string_concat("Edit the registered tile grid for ",string_concat(key," separately")));
    }
    if d.has(next.snapshot,"material") && !packs.equal(d.get(next.snapshot,"material"),d.get(before.snapshot,"material")) {
        return f.fail(string_concat("Edit the registered tileset material for ",string_concat(key," separately")));
    }
    return f.ok(scene);
}
pub fn register(scene:j.Json,key:String,raw:j.Json)->d.View {
    let issue=check(scene);
    if issue!="" {return f.fail(issue);}
    if !img.validId(key) {return f.fail("Use a lowercase tileset ID with letters, digits, and dashes");}
    let sources=props.mapAt(scene,"tilesets");
    if !d.object(sources) {return f.fail("Scene tilesets need a map of image sources");}
    if d.has(sources,key) {return compare(scene,key,raw);}
    let library=prepare(m.set(sources,key,raw),props.mapAt(scene,"tilesetDefaults"));
    if library.error!="" {return f.fail(library.error);}
    return f.ok(m.set(scene,"tilesets",m.set(sources,key,d.get(library.sources,key))));
}
fn integral(v:f64)->Bool {return is_finite(v) && floor(v)==v && v>=-9007199254740991f64 && v<=9007199254740991f64;}
fn validPick(row:j.Json)->Bool {return d.text(row,"format")=="ink-studio/tileset-selection" && f.number(row,"version")==1f64;}
pub fn pick(key:String,asset:j.Json,raw:j.Json)->d.View {
    let spec=sheets.Shape_fits_0{width:f.number(asset,"width"),height:f.number(asset,"height")};
    let rect=sheets.Shape_fits_1{x:f.number(raw,"x"),y:f.number(raw,"y"),width:f.number(raw,"width"),height:f.number(raw,"height")};
    if !sheets.fits(spec,rect) || !integral(rect.x) || !integral(rect.y) || !integral(rect.width) || !integral(rect.height) {
        return f.fail("Use whole texels inside the tileset with positive width and height");
    }
    return f.ok(j.object([m.text("format","ink-studio/tileset-selection"),d.member("version",j.number("1")),m.text("tileset",key),
        d.member("x",m.number(rect.x)),d.member("y",m.number(rect.y)),d.member("width",m.number(rect.width)),d.member("height",m.number(rect.height))]));
}
fn crop(asset:j.Json,selection:j.Json)->j.Json {
    let w=assets.word(f.number(selection,"width"));
    let h=assets.word(f.number(selection,"height"));
    let channels:u32=if d.text(asset,"encoding")=="indexed8" {1} else {4};
    let stride=channels*assets.word(f.number(asset,"width"));
    let first=stride*assets.word(f.number(selection,"y"))+channels*assets.word(f.number(selection,"x"));
    let bytes=archive.decode(d.text(asset,"data"));
    let initial:Buffer<u32>=Buffer.empty();
    let span=w*channels;
    let copied=repeat_until(span*h,initial,fn(v)=>false,fn(i)=>fn(v)=>v.push(bytes.at_or(first+stride*quot_or(i,span,0)+rem_or(i,span,0),0)));
    let size=j.object([d.member("width",m.integer(w)),d.member("height",m.integer(h))]);
    return d.overlay(asset,d.fields(size).concat([m.text("data",img.encodeRaster(copied.freeze())),d.member("tileSize",size)]));
}
pub fn extract(scene:j.Json,key:String,target:String,rect:j.Json)->d.View {
    let issue=check(scene);
    if issue!="" {return f.fail(issue);}
    if key==target {return f.fail("Extract the crop under a different tileset ID");}
    let asset=source(fromScene(scene),key);
    if asset.error!="" {return asset;}
    let selection=pick(key,asset.snapshot,rect);
    if selection.error!="" {return selection;}
    return register(scene,target,crop(asset.snapshot,selection.snapshot));
}
pub fn gridPatch(scene:j.Json,key:Option<String>,size:j.Json)->d.View {
    let issue=check(scene);
    if issue!="" {return f.fail(issue);}
    let id=key.fold(fn(v)=>v,fn(unit)=>"");
    let sources=d.get(scene,"tilesets");
    if key.fold(fn(v)=>!img.validId(v) || !d.has(sources,v),fn(unit)=>false) {return f.fail(string_concat("Unknown tileset ",id));}
    let current=if id=="" {d.get(scene,"tilesetDefaults")} else {d.get(sources,id)};
    let normalized=img.tileSize(size);
    if normalized.error!="" {return normalized;}
    let resets=img.layoutKeys().filter(fn(k)=>d.has(d.get(current,"tileSize"),k)).map(fn(k)=>d.member(k,j.number("0")));
    let fields=if size==j.null() {j.null()} else {d.overlay(j.object(resets),d.fields(normalized.snapshot))};
    let row=m.set(current,"tileSize",fields);
    let patch=if id=="" {j.object([d.member("tilesetDefaults",row)])} else {j.object([d.member("tilesets",m.set(sources,id,row))])};
    let result=grid(fromScene(d.overlay(scene,d.fields(patch))),key);
    if result.error!="" {return result;}
    return f.ok(j.object([d.member("patch",patch),d.member("grid",result.snapshot)]));
}
pub fn scalePatch(scene:j.Json,density:j.Json)->d.View {
    let issue=check(scene);
    if issue!="" {return f.fail(issue);}
    if density!=j.null() && img.positiveScale(d.number(density),"Texels per unit").fold(fn(v)=>false,fn(e)=>true) {
        return f.fail("Texels per unit must be a finite positive number");
    }
    return f.ok(j.object([d.member("tilesetDefaults",m.set(d.get(scene,"tilesetDefaults"),"texelsPerUnit",density))]));
}
pub fn commit(editor:d.Editor,result:d.View,label:String)->d.Editor {
    if result.error!="" {return d.Editor{..editor,error:result.error};}
    let patch=m.defaults(result.snapshot,"patch",result.snapshot);
    return links.commit(editor,links.Plan{patch:patch,report:j.null(),error:""},label);
}
