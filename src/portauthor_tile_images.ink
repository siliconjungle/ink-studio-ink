module StudioAuthorTileImages;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_references.ink" as a;
import "portauthor_properties.ink" as props;
import "portauthor_assets.ink" as assets;
import "portauthor_archive.ink" as archive;
import "portauthor_tile_palette.ink" as m;
import "portauthor_tiles.ink" as tiles;
import "portauthor_sheets.ink" as sheets;
import "portauthor_records.ink" as records;

pub fn validId(id:String)->Bool {return id!="constructor" && tiles.validId(a.bytes(id).map(fn(c)=>f64_from_u32(c)));}
pub fn dimensions(width:f64,height:f64)->String {
    return if tiles.edge(width) && tiles.edge(height) {""} else {"Tileset images need dimensions from 1 to 2048 texels per side"};
}
pub fn positiveScale(value:f64,label:String)->Result<f64,String> {
    if !tiles.positive(value) {return Err(string_concat(label," must be a finite positive number"));}
    return Ok(value);
}
fn char(value:u32)->String {
    return string_slice("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/",value,value+1).fold(fn(v)=>v,fn(e)=>"");
}
fn quartet(bytes:List<u32>,i:u32)->String {
    let x=bytes.at_or(i,0);
    let y=bytes.at_or(i+1,0);
    let z=bytes.at_or(i+2,0);
    let first=string_concat(char(quot_or(x,4,0)),char(16*rem_or(x,4,0)+quot_or(y,16,0)));
    let c=if i+1<length(bytes) {char(4*rem_or(y,16,0)+quot_or(z,64,0))} else {"="};
    let last=if i+2<length(bytes) {char(rem_or(z,64,0))} else {"="};
    return string_concat(first,string_concat(c,last));
}
fn pair(rows:List<String>)->List<String> {
    let start:Buffer<String>=Buffer.empty();
    let result=repeat_until(quot_or(length(rows)+1,2,0),start,fn(v)=>false,fn(i)=>fn(v)=>
        v.push(string_concat(rows.at_or(2*i,""),rows.at_or(2*i+1,""))));
    return result.freeze();
}
pub fn encodeRaster(bytes:List<u32>)->String {
    let start:Buffer<String>=Buffer.empty();
    let parts=repeat_until(quot_or(length(bytes)+2,3,0),start,fn(v)=>false,fn(i)=>fn(v)=>v.push(quartet(bytes,3*i)));
    let output=repeat_until(32,parts.freeze(),fn(rows)=>length(rows)<2,fn(i)=>fn(rows)=>pair(rows));
    return output.at_or(0,"");
}
fn digit(c:u32)->u32 {
    if c>=48 && c<=57 {return c-48;}
    if c>=65 && c<=70 {return c-55;}
    if c>=97 && c<=102 {return c-87;}
    return 256;
}
fn color(value:String)->List<u32> {
    if value=="transparent" {return [0,0,0,0];}
    let n=string_byte_len(value);
    if (n!=7 && n!=9) || records.byteAt(value,0)!=35 {return [];}
    let indices:List<u32>=[1,3,5,7];
    let channels=indices.map(fn(i)=>if i<n {16*digit(records.byteAt(value,i))+digit(records.byteAt(value,i+1))} else {255});
    return if length(channels.filter(fn(c)=>c>255))>0 {[]} else {channels};
}
fn header(width:f64,height:f64,encoding:String,data:String)->j.Json {
    return j.object([d.member("version",j.number("1")),d.member("width",m.number(width)),d.member("height",m.number(height)),
        m.text("encoding",encoding),m.text("data",data)]);
}
pub fn blank(request:j.Json)->d.View {
    let w=f.number(request,"width");
    let h=f.number(request,"height");
    let issue=dimensions(w,h);
    if issue!="" {return f.fail(issue);}
    let pixel=color(f.string(m.defaults(request,"background",j.text("transparent"))));
    if length(pixel)==0 {return f.fail("Drawing color must be #rrggbb or #rrggbbaa");}
    let initial:Buffer<u32>=Buffer.empty();
    let bytes=repeat_until(assets.word(4f64*w*h),initial,fn(b)=>false,fn(i)=>fn(b)=>b.push(pixel.at_or(rem_or(i,4,0),0)));
    return f.ok(header(w,h,"rgba8",encodeRaster(bytes.freeze())));
}
fn layoutKeys()->List<String> {return ["paddingX","paddingY","offsetX","offsetY"];}
fn offset(v:f64)->Bool {return is_finite(v) && v>=0f64 && v<=2048f64 && floor(v)==v;}
fn tileSize(raw:j.Json)->d.View {
    if raw==j.null() {return f.ok(j.null());}
    if !a.only(raw,["width","height"].concat(layoutKeys())) || !tiles.edge(f.number(raw,"width")) || !tiles.edge(f.number(raw,"height")) {
        return f.fail("Tile size needs an integer width and height from 1 to 2048 texels");
    }
    let keys=layoutKeys().filter(fn(key)=>d.has(raw,key));
    if length(keys.filter(fn(key)=>!offset(f.number(raw,key))))!=0 {return f.fail("Tile padding and offsets need integer distances from 0 to 2048 texels");}
    let fields=["width","height"].concat(keys.filter(fn(key)=>f.number(raw,key)>0f64));
    return f.ok(j.object(fields.map(fn(key)=>d.member(key,d.get(raw,key)))));
}
fn material(source:j.Json)->d.View {
    if !d.has(source,"material") {return f.ok(j.null());}
    let raw=d.get(source,"material");
    let base=j.object([m.text("lighting","lit"),d.member("emissiveGain",j.number("0")),m.text("alphaMode","mask"),
        d.member("alphaCutoff",j.number("0.5")),m.text("sidedness","double"),m.text("minFilter","nearest"),m.text("magFilter","nearest")]);
    if !a.only(raw,props.keys(base)) {return f.fail("Expected a tileset material settings object");}
    let rule=d.overlay(base,d.fields(raw));
    let filter=["nearest","linear"];
    if !m.has(["lit","unlit"],d.text(rule,"lighting")) || !m.has(["opaque","mask","blend"],d.text(rule,"alphaMode")) ||
        !m.has(["front","double"],d.text(rule,"sidedness")) || !m.has(filter,d.text(rule,"minFilter")) || !m.has(filter,d.text(rule,"magFilter")) ||
        !sheets.gain(sheets.Shape_gain_0{emissiveGain:f.number(rule,"emissiveGain"),alphaCutoff:f.number(rule,"alphaCutoff")}) {
        return f.fail("Invalid tileset lighting, emissive gain, alpha, sidedness or filter settings");
    }
    return f.ok(rule);
}
fn validIndexed(source:j.Json)->Bool {
    let colors=f.vector(source,"palette");
    let alpha=m.defaults(source,"alpha",j.array([]));
    if length(colors)==0 || length(colors)>256 || !a.array(alpha) || length(a.items(alpha))>length(colors) {return false;}
    if length(colors.filter(fn(v)=>!is_finite(v) || v<0f64 || v>16777215f64 || floor(v)!=v))>0 {return false;}
    return length(assets.numbers(alpha).filter(fn(v)=>!is_finite(v) || v<0f64 || v>255f64 || floor(v)!=v))==0;
}
fn indexed(source:j.Json,base:j.Json)->d.View {
    let initial=m.set(base,"palette",d.get(source,"palette"));
    let alpha=m.optional(initial,"alpha",d.get(source,"alpha"),d.has(source,"alpha"));
    let metadata=d.get(source,"paletteMetadata");
    var result:j.Json=alpha;
    if d.has(source,"paletteMetadata") {
        if !a.only(metadata,["swatchIds","swatchLabels","lockedSwatches","ramps"]) || !a.array(d.get(metadata,"swatchIds")) {
            return f.fail("Indexed tileset palette metadata needs swatch IDs and optional labels, locks, and ramps");
        }
        let named=m.namedPalette(source);
        if named.error!="" {return named;}
        result=m.set(alpha,"paletteMetadata",m.paletteMetadata(named.snapshot));
    }
    let count=length(f.values(source,"palette"));
    if length(archive.decode(d.text(source,"data")).filter(fn(i)=>i>=count))>0 {return f.fail("Tileset image uses an index outside its palette");}
    return f.ok(result);
}
pub fn image(source:j.Json)->d.View {
    let encoding=d.text(source,"encoding");
    let slots=encoding=="indexed8";
    if f.number(source,"version")!=1f64 || (!slots && encoding!="rgba8") {return f.fail("Expected a version 1 tileset image");}
    let w=f.number(source,"width");
    let h=f.number(source,"height");
    let issue=dimensions(w,h);
    if issue!="" {return f.fail(issue);}
    let rule=material(source);
    if rule.error!="" {return rule;}
    let size=tileSize(d.get(source,"tileSize"));
    if size.error!="" {return size;}
    let fields=["version","width","height","encoding","data","tileSize","material"];
    let keys=if slots {fields.concat(["palette","alpha","paletteMetadata"])} else {fields};
    let bytes=sheets.layout(sheets.Shape_layout_0{width:w,height:h},slots).bytes;
    if !a.only(source,keys) || !assets.encoded(d.text(source,"data"),assets.word(bytes)) || (slots && !validIndexed(source)) {
        return f.fail(string_concat("Invalid ",string_concat(encoding," tileset image data")));
    }
    let base=header(w,h,encoding,d.text(source,"data"));
    let grid=m.optional(base,"tileSize",size.snapshot,size.snapshot!=j.null());
    let value=m.optional(grid,"material",rule.snapshot,rule.snapshot!=j.null());
    return if slots {indexed(source,value)} else {f.ok(value)};
}
record Raster {width:u32,height:u32,pixels:List<u32>,error:String,}
fn rgba(bytes:List<u32>,source:j.Json)->List<u32> {
    let colors=f.vector(source,"palette").map(fn(n)=>assets.word(n));
    let alpha=f.vector(source,"alpha").map(fn(n)=>assets.word(n));
    var pixels:Buffer<u32>=Buffer.empty();
    for slot in bytes {
        let word=colors.at_or(slot,0);
        pixels=pixels.push(quot_or(word,65536,0)).push(rem_or(quot_or(word,256,0),256,0)).push(rem_or(word,256,0)).push(alpha.at_or(slot,255));
    }
    return pixels.freeze();
}
fn decode(source:j.Json)->Raster {
    let bytes=archive.decode(d.text(source,"data"));
    let pixels=if d.text(source,"encoding")=="indexed8" {rgba(bytes,source)} else {bytes};
    return Raster{width:assets.word(f.number(source,"width")),height:assets.word(f.number(source,"height")),pixels:pixels,error:""};
}
