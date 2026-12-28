module StudioAuthorTileSources;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_records.ink" as records;
import "portauthor_references.ink" as a;
import "portauthor_properties.ink" as props;
import "portauthor_tile_palette.ink" as m;
import "portauthor_tilesets.ink" as t;
import "portauthor_tiles.ink" as tiles;
import "portauthor_tile_collections.ink" as c;
import "portauthor_edits.ink" as edits;
import "portauthor_packs.ink" as packs;
import "portauthor_assets.ink" as assets;

fn truth(row:j.Json,key:String)->Bool {return f.fallback(d.get(row,key),j.null())!=j.null();}
fn name(id:String)->Bool {return records.named(id) && f.label(id,256)!="";}
fn nums(values:List<f64>)->j.Json {return j.array(values.map(fn(x)=>m.number(x)));}
fn version(format:String)->j.Json {return j.object([m.text("format",format),d.member("version",j.number("1"))]);}
fn pair(x:f64,y:f64)->j.Json {return nums([x,y]);}
pub fn sameMaterial(left:j.Json,right:j.Json)->Bool {return packs.equal(left,right);}
pub fn isSourceBinding(value:j.Json)->Bool {
    let data=d.get(value,"data");
    return edits.sourceFace(d.text(value,"domain"),d.text(data,"format"),f.number(data,"version"));
}
pub fn sourceCorners(binding:j.Json,count:u32)->Option<List<u32>> {
    if count==4 {return Some([0,1,2,3]);}
    let slots=f.vector(d.get(binding,"data"),"uvCorners");
    if count==3 && !truth(binding,"review") && isSourceBinding(binding) && length(slots)==3 &&
        tiles.slots(slots.at_or(0,0f64),slots.at_or(1,0f64),slots.at_or(2,0f64)) {return Some(slots.map(fn(n)=>assets.word(n)));}
    return None;
}
record Binding {before:j.Json,binding:j.Json,}
// Return None for the original reference and Some for a replacement, even if equal.
pub fn sourceBindings(row:j.Json,id:String,update:fn(Binding)->Option<j.Json>)->j.Json {
    var changes:Buffer<j.Json>=Buffer.empty();
    var bindings:Buffer<j.Json>=Buffer.empty();
    for binding in f.values(row,"bindings") {
        let before=d.get(binding,"data");
        let pick=d.get(before,"selection");
        let valid=length(["x","y","width","height"].filter(fn(k)=>!t.integral(f.number(pick,k))))==0;
        let eligible=isSourceBinding(binding) && d.text(pick,"tileset")==id && valid;
        let after=if eligible {update(Binding{before:before,binding:binding}).fold(fn(v)=>v,fn(unit)=>j.null())} else {j.null()};
        if after!=j.null() {
            changes=changes.push(j.object([d.member("face",d.get(binding,"element")),d.member("binding",d.get(binding,"id")),d.member("before",before),d.member("after",after)]));
            bindings=bindings.push(m.set(binding,"data",after));
        } else {bindings=bindings.push(binding);}
    }
    let result=j.object([d.member("changes",j.array(changes.freeze()))]);
    return m.optional(result,"bindings",j.array(bindings.freeze()),d.has(row,"bindings"));
}
record Crop {source:j.Json,pigmentUV:List<j.Json>,error:String,}
fn bad(msg:String)->Crop {return Crop{source:j.null(),pigmentUV:[],error:msg};}
fn paintCorners(rows:List<j.Json>,paint:j.Json)->List<j.Json> {
    var result:Buffer<j.Json>=buffer_fill(4,j.null());
    var i:u32=0;
    for row in rows {result=result.set(c.destination(paint,i),row);i=i+1;}
    return result.freeze();
}
pub fn cropSource(asset:j.Json,crop:j.Json,bounds:Option<List<f64>>,paint:Option<j.Json>)->Crop {
    let x=f.number(crop,"x");
    let y=f.number(crop,"y");
    let w=f.number(crop,"width");
    let h=f.number(crop,"height");
    let rect=bounds.fold(fn(v)=>v,fn(unit)=>[x,y,x+w,y+h]);
    let u=tiles.centers(rect.at_or(0,x),rect.at_or(2,x+w),x,w,f.number(asset,"width"));
    let v=tiles.centers(rect.at_or(1,y),rect.at_or(3,y+h),y,h,f.number(asset,"height"));
    let uv=[pair(u.at_or(0,0f64),v.at_or(1,0f64)),pair(u.at_or(1,0f64),v.at_or(1,0f64)),
        pair(u.at_or(1,0f64),v.at_or(0,0f64)),pair(u.at_or(0,0f64),v.at_or(0,0f64))];
    let size=pair(f.number(asset,"width"),f.number(asset,"height"));
    let base=d.overlay(version("ink-studio/tileset-face-source"),[d.member("selection",crop),d.member("atlasSize",size)]);
    return Crop{source:paint.fold(fn(row)=>m.set(base,"paint",row),fn(unit)=>base),
        pigmentUV:paint.fold(fn(row)=>paintCorners(uv,row),fn(unit)=>uv),error:""};
}
fn choice(row:j.Json)->d.View {
    let key=d.has(row,"key");
    let step=f.number(row,"step");
    let index=f.number(row,"sequenceIndex");
    let valid=if key {!props.blank(d.text(row,"key")) && !d.has(row,"step") && !d.has(row,"sequenceIndex")} else {
        t.integral(step) && t.integral(index) && index>=0f64 && index<=step};
    if !valid || props.blank(d.text(row,"collection")) || props.blank(d.text(row,"entry")) || !t.integral(f.number(row,"seed")) {
        return f.fail("A collection pick needs its entry, seed, and key or sequence step");
    }
    let keys=["collection","entry","seed"].concat(if key {["key"]} else {["step","sequenceIndex"]});
    return f.ok(j.object(keys.map(fn(k)=>d.member(k,d.get(row,k)))));
}
fn inset(crop:j.Json,row:j.Json)->d.View {
    if !a.only(row,["left","right","top","bottom"]) || length(d.fields(row).filter(fn(q)=>!is_finite(d.number(q.value)) || d.number(q.value)<0f64))>0 {
        return f.fail("UV insets need nonnegative finite texel distances for top, bottom, left, or right");
    }
    let x=f.number(crop,"x");
    let y=f.number(crop,"y");
    let left=x+t.offset(row,"left");
    let top=y+t.offset(row,"top");
    let right=x+f.number(crop,"width")-t.offset(row,"right");
    let bottom=y+f.number(crop,"height")-t.offset(row,"bottom");
    if left>=right || top>=bottom {return f.fail("UV insets must leave a positive sampling width and height");}
    return f.ok(nums([left,top,right,bottom]));
}
fn paintSource(asset:j.Json,crop:j.Json,selection:j.Json,req:j.Json)->Crop {
    let picked=d.has(selection,"collectionChoice");
    let address=if picked {choice(d.get(selection,"collectionChoice"))} else {f.ok(j.null())};
    if address.error!="" {return bad(address.error);}
    if picked && (!d.has(selection,"paint") || d.has(req,"paint")) {return bad("Use the recorded paint orientation with a seeded collection pick");}
    let raw=m.defaults(req,"paint",d.get(selection,"paint"));
    let paint=if d.has(req,"paint") || d.has(selection,"paint") {c.paintOrientation(raw)} else {f.ok(j.null())};
    if paint.error!="" {return bad(paint.error);}
    let edges=if d.has(req,"uvInset") {inset(crop,d.get(req,"uvInset"))} else {f.ok(j.null())};
    if edges.error!="" {return bad(edges.error);}
    let bounds:Option<List<f64>>=if edges.snapshot==j.null() {None} else {Some(assets.numbers(edges.snapshot))};
    let result=cropSource(asset,crop,bounds,if paint.snapshot==j.null() {None} else {Some(paint.snapshot)});
    return Crop{..result,source:m.optional(result.source,"collectionChoice",address.snapshot,picked)};
}
fn selected(scene:j.Json,req:j.Json)->Crop {
    let selection=d.get(req,"selection");
    let id=d.display(selection,"tileset");
    let asset=t.source(t.fromScene(scene),id);
    if asset.error!="" {return bad(asset.error);}
    let crop=t.pick(id,asset.snapshot,selection);
    if crop.error!="" {return bad(crop.error);}
    return paintSource(asset.snapshot,crop.snapshot,selection,req);
}
fn conflict(reason:String,key:String,id:String)->j.Json {return j.object([m.text("reason",reason),m.text(key,id)]);}
fn conflicts(row:j.Json,slot:j.Json,material:String,key:String,definition:j.Json)->List<j.Json> {
    let used=length(f.values(d.get(row,"document"),"faces").filter(fn(v)=>d.text(v,"material")==material))>0;
    var issues:List<j.Json>=[];
    if (if slot==j.null() {used} else {d.text(d.get(slot,"texture"),"tileset")!=key}) {
        issues=issues.concat([conflict("material-in-use","material",material)]);
    }
    if slot!=j.null() && definition!=j.null() && !sameMaterial(slot,definition) {
        issues=issues.concat([conflict("different-material-definition","material",material)]);
    }
    if length(f.values(row,"bakes").filter(fn(v)=>d.text(v,"material")==material))>0 {
        issues=issues.concat([conflict("material-has-bake","material",material)]);
    }
    return issues;
}
pub fn extrusionBrush(scene:j.Json,row:j.Json,brush:j.Json,requested:Option<String>)->d.View {
    if !a.only(brush,["selection","paint","uvInset"]) || !t.validPick(d.get(brush,"selection")) || requested.fold(fn(id)=>!name(id),fn(unit)=>false) {
        return f.fail("Sidewall brush needs a version 1 exact tileset selection and optional paint orientation and UV inset");
    }
    let crop=selected(scene,brush);
    if crop.error!="" {return f.fail(crop.error);}
    let key=d.text(d.get(brush,"selection"),"tileset");
    let material=requested.fold(fn(id)=>id,fn(unit)=>string_concat("tileset/",key));
    let slot=f.find(f.values(row,"materials"),material);
    let issues=conflicts(row,slot,material,key,j.null()).map(fn(q)=>d.overlay(q,[m.text("kind","extrusion-brush-material-conflict"),m.text("tileset",key)]));
    let result=j.object([d.member("source",crop.source),d.member("pigmentUV",j.array(crop.pigmentUV)),m.text("material",material),d.member("issues",j.array(issues))]);
    return f.ok(m.optional(result,"slot",slot,slot!=j.null()));
}
fn materialRow(material:String,source:j.Json)->j.Json {
    let texture=j.object([d.member("tileset",d.get(d.get(source,"selection"),"tileset"))]);
    return j.object([m.text("id",material),d.member("texture",texture)]);
}
fn binding(id:String,face:String,source:j.Json)->j.Json {
    return j.object([m.text("id",id),m.text("domain","faces"),m.text("element",face),d.member("data",source)]);
}
pub fn extrusionUpdates(row:j.Json,side:j.Json)->j.Json {
    let faces=f.values(side,"faces");
    if d.text(side,"mode")!="brush" || length(faces)==0 {return j.object([]);}
    let source=d.get(side,"source");
    var used:List<String>=f.ids(f.values(row,"bindings"));
    var added:Buffer<j.Json>=Buffer.empty();
    for face in faces {
        let key=d.text(face,"face");
        let base=string_concat("tileset/",key);
        let prior=used;
        let id=repeat_until(length(prior),base,fn(v)=>!m.has(prior,v),fn(i)=>fn(v)=>string_concat(base,string_concat("/",d.token(f64_from_u32(i+2)))));
        used=used.concat([id]);
        added=added.push(binding(id,key,source));
    }
    let result=j.object([d.member("addBindings",j.array(added.freeze()))]);
    let materials=f.values(row,"materials").concat([materialRow(d.text(side,"material"),source)]);
    return m.optional(result,"materials",j.array(materials),truth(side,"createsMaterial"));
}
