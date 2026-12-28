module StudioAuthorTileCollections;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_properties.ink" as props;
import "portauthor_references.ink" as a;
import "portauthor_tile_palette.ink" as m;
import "portauthor_tilesets.ink" as t;
import "portauthor_sheets.ink" as sheets;
import "portauthor_tiles.ink" as tiles;
import "portauthor_assets.ink" as assets;
import "portauthor_records.ink" as records;
import "portauthor_scene_links.ink" as links;

fn boolean(v:j.Json)->Bool {return v==j.boolean(false) || v==j.boolean(true);}
pub fn paintOrientation(row:j.Json)->d.View {
    if !a.only(row,["rotation","flipX","flipY"]) {return f.fail("Paint orientation needs a rotation and optional flipX and flipY");}
    let angle=m.defaults(row,"rotation",j.number("0"));
    let x=m.defaults(row,"flipX",j.boolean(false));
    let y=m.defaults(row,"flipY",j.boolean(false));
    if !sheets.angle(d.number(angle)) || !boolean(x) || !boolean(y) {
        return f.fail("Paint rotation must be 0, 90, 180, or 270 degrees and reflections must be boolean");
    }
    return f.ok(j.object([d.member("rotation",angle),d.member("flipX",x),d.member("flipY",y)]));
}
fn destination(paint:j.Json,index:u32)->u32 {
    return tiles.destination(index,t.offset(paint,"rotation"),d.get(paint,"flipX")==j.boolean(true),d.get(paint,"flipY")==j.boolean(true));
}
fn orientations(raw:j.Json)->d.View {
    let rows=a.items(raw);
    if length(rows)==0 || length(rows)>8 {return f.fail("Collection orientations need 1 to 8 distinct paint transforms");}
    let checked=rows.map(fn(row)=>paintOrientation(row));
    let errors=checked.filter(fn(v)=>v.error!="");
    if length(errors)>0 {return errors.at_or(0,f.fail(""));}
    let paints=checked.map(fn(v)=>v.snapshot);
    let keys=paints.map(fn(row)=>d.token(f64_from_u32(4*destination(row,0)+destination(row,1))));
    if !m.unique(keys) {return f.fail("Collection orientations must have distinct paint transforms");}
    return f.ok(j.array(paints));
}
fn entry(library:t.Library,raw:j.Json,keys:List<String>,i:u32)->d.View {
    let id=d.text(raw,"id");
    if !a.only(raw,["id","weight","selection"]) || !m.validName(id) {return f.fail("Each tile collection entry needs an ID, weight, and selection");}
    if a.slot(keys,id)<i {return f.fail(string_concat("Duplicate tile collection entry ",id));}
    let weight=f.number(raw,"weight");
    if !is_finite(weight) || !sheets.weight(weight) {return f.fail(string_concat("Tile collection weight must be finite and nonnegative for ",id));}
    let selection=d.get(raw,"selection");
    if !t.validPick(selection) {return f.fail(string_concat("Expected a version 1 exact texel pick for ",id));}
    let key=d.display(selection,"tileset");
    let asset=t.source(library,key);
    if asset.error!="" {return asset;}
    let selected=t.pick(key,asset.snapshot,selection);
    if selected.error!="" {return selected;}
    return f.ok(j.object([m.text("id",id),d.member("weight",m.number(weight)),d.member("selection",selected.snapshot)]));
}
fn version(doc:j.Json)->Bool {return d.text(doc,"format")=="ink-studio/tileset-collection" && f.number(doc,"version")==1f64;}
fn build(req:j.Json,rows:List<j.Json>,ids:List<String>)->d.View {
    if length(rows.filter(fn(row)=>f.number(row,"weight")>0f64))==0 {return f.fail("A tile collection needs a positive weight");}
    let sequence=f.strings(d.get(req,"sequence"));
    if d.has(req,"sequence") && (length(sequence)==0 || !m.known(ids,sequence)) {
        return f.fail("A tile collection sequence needs a nonempty array of existing entry IDs");
    }
    let sorted=links.sorted(ids).map(fn(id)=>rows.at_or(a.slot(ids,id),j.null()));
    let base=j.object([m.text("format","ink-studio/tileset-collection"),d.member("version",j.number("1")),d.member("id",d.get(req,"id")),d.member("entries",j.array(sorted))]);
    let result=m.optional(base,"sequence",d.get(req,"sequence"),d.has(req,"sequence"));
    if !d.has(req,"orientations") {return f.ok(result);}
    let paints=orientations(d.get(req,"orientations"));
    if paints.error!="" {return paints;}
    return f.ok(m.set(result,"orientations",paints.snapshot));
}
pub fn create(scene:j.Json,req:j.Json)->d.View {
    let rows=f.values(req,"entries");
    if !a.only(req,["format","version","id","entries","sequence","orientations"]) || !m.validName(d.text(req,"id")) || length(rows)==0 {
        return f.fail("A tile collection needs an ID and a nonempty list of entries");
    }
    if (d.has(req,"format") || d.has(req,"version")) && !version(req) {return f.fail("Expected a version 1 tile collection");}
    let library=t.fromScene(scene);
    if library.error!="" {return f.fail(library.error);}
    let ids=f.ids(rows);
    let entries=rows.map_indexed(fn(i)=>fn(row)=>entry(library,row,ids,i));
    let errors=entries.filter(fn(v)=>v.error!="");
    if length(errors)>0 {return errors.at_or(0,f.fail(""));}
    return build(req,entries.map(fn(v)=>v.snapshot),ids);
}
fn read(scene:j.Json,doc:j.Json)->d.View {
    if !version(doc) {return f.fail("Expected a version 1 tile collection");}
    return create(scene,doc);
}
pub fn inspect(scene:j.Json,doc:j.Json)->d.View {
    return probabilities(read(scene,doc));
}
fn probabilities(checked:d.View)->d.View {
    if checked.error!="" {return checked;}
    let entries=f.values(checked.snapshot,"entries");
    let totals=sheets.totals(entries.map(fn(row)=>f.number(row,"weight")));
    let largest=totals.at_or(0,1f64);
    let sum=totals.at_or(1,1f64);
    let rows=entries.map(fn(row)=>m.set(row,"probability",m.number(sheets.probability(f.number(row,"weight"),largest,sum))));
    return f.ok(j.object([d.member("collection",checked.snapshot),d.member("entries",j.array(rows))]));
}

// The hash input is the exact compact JSON array used by the toolkit.
// Escape the key before hashing its UTF-16 units, including surrogate pairs.
fn quote(text:String)->String {return string_concat("\"",string_concat(d.quoted(text),"\""));}
fn join(parts:List<String>)->String {
    var out:String="";
    for part in parts {out=string_concat(out,part);}
    return out;
}
fn decimal(n:f64)->String {return if n==0f64 {"0"} else {d.token(n)};}
fn roll(text:String)->f64 {return sheets.roll(records.hashText(text,None));}
record Sampler {id:String,entries:List<j.Json>,paints:List<j.Json>,seed:j.Json,error:String,}
fn bad(error:String)->Sampler {return Sampler{id:"",entries:[],paints:[],seed:j.null(),error:error};}
pub fn prepareWeighted(scene:j.Json,doc:j.Json,seed:f64)->Sampler {
    if !t.integral(seed) {return bad("Sampling a tile collection needs a safe integer seed");}
    if !version(doc) {return bad("Expected a version 1 tile collection");}
    let report=probabilities(create(scene,doc));
    if report.error!="" {return bad(report.error);}
    let collection=d.get(report.snapshot,"collection");
    return Sampler{id:d.text(collection,"id"),entries:f.values(report.snapshot,"entries"),paints:f.values(collection,"orientations"),seed:m.number(seed),error:""};
}
pub fn prepareSequence(scene:j.Json,doc:j.Json,seed:Option<f64>)->Sampler {
    let checked=read(scene,doc);
    if checked.error!="" {return bad(checked.error);}
    let collection=checked.snapshot;
    let sequence=f.strings(d.get(collection,"sequence"));
    if length(sequence)==0 {return bad("The tile collection has no authored sequence");}
    let paints=f.values(collection,"orientations");
    if !seed.fold(fn(n)=>t.integral(n),fn(unit)=>length(paints)==0) {return bad("Playing tile orientations needs a safe integer seed");}
    let rows=f.values(collection,"entries");
    let entries=sequence.map(fn(id)=>f.find(rows,id));
    return Sampler{id:d.text(collection,"id"),entries:entries,paints:paints,seed:seed.fold(fn(n)=>m.number(n),fn(unit)=>j.null()),error:""};
}
fn oriented(s:Sampler,receipt:j.Json,address:j.Json,token:String)->d.View {
    if length(s.paints)==0 {return f.ok(receipt);}
    let id=d.text(receipt,"id");
    let key=join(["[\"paint\",",quote(s.id),",",decimal(d.number(s.seed)),",",quote(id),",",token,"]"]);
    let index=assets.word(sheets.turn(roll(key),f64_from_u32(length(s.paints))));
    let paint=s.paints.at_or(index,j.null());
    let choice=d.overlay(j.object([m.text("collection",s.id),m.text("entry",id),d.member("seed",s.seed)]),d.fields(address));
    let selection=d.overlay(d.get(receipt,"selection"),[d.member("paint",paint),d.member("collectionChoice",choice)]);
    return f.ok(d.overlay(receipt,[d.member("paint",paint),d.member("selection",selection)]));
}
pub fn weightedAt(s:Sampler,key:String)->d.View {
    if s.error!="" {return f.fail(s.error);}
    if props.blank(key) {return f.fail("Sampling a tile collection needs a nonempty key");}
    let token=join(["[",quote(s.id),",",decimal(d.number(s.seed)),",",quote(key),"]"]);
    let probabilities=s.entries.map(fn(row)=>f.number(row,"probability"));
    let selected=s.entries.at_or(sheets.chooseEntry(probabilities,roll(token)),j.null());
    let base=j.object([m.text("collection",s.id),d.member("version",j.number("1")),d.member("seed",s.seed),m.text("key",key)]);
    return oriented(s,d.overlay(base,d.fields(selected)),j.object([m.text("key",key)]),join(["{\"key\":",quote(key),"}"]));
}
pub fn sequenceAt(s:Sampler,step:f64)->d.View {
    if s.error!="" {return f.fail(s.error);}
    if !t.integral(step) || step<0f64 {return f.fail("A tile sequence step must be a nonnegative safe integer");}
    let index=sheets.sequenceIndex(step,f64_from_u32(length(s.entries)));
    let address=j.object([d.member("step",m.number(step)),d.member("sequenceIndex",m.number(index))]);
    let base=d.overlay(j.object([m.text("collection",s.id),d.member("version",j.number("1"))]),d.fields(address));
    let header=m.optional(base,"seed",s.seed,s.seed!=j.null());
    let receipt=d.overlay(header,d.fields(s.entries.at_or(assets.word(index),j.null())));
    return oriented(s,receipt,address,join(["{\"step\":",decimal(step),",\"sequenceIndex\":",decimal(index),"}"]));
}
pub fn sample(scene:j.Json,doc:j.Json,seed:f64,key:String)->d.View {return weightedAt(prepareWeighted(scene,doc,seed),key);}
pub fn play(scene:j.Json,doc:j.Json,step:Option<f64>,seed:Option<f64>)->d.View {
    return sequenceAt(prepareSequence(scene,doc,seed),step.fold(fn(n)=>n,fn(unit)=>0f64));
}
