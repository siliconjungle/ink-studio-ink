module StudioAuthorTilePalette;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_references.ink" as a;
import "portauthor_properties.ink" as props;
import "portauthor_packages.ink" as packs;
import "portauthor_sheets.ink" as sheets;
import "portauthor_assets.ink" as assets;

fn text(key:String,value:String)->j.Member {return d.member(key,j.text(value));}
fn number(v:f64)->j.Json {return j.number(if v==0f64 {"0"} else {d.token(v)});}
fn integer(i:u32)->j.Json {return number(f64_from_u32(i));}
fn strings(ids:List<String>)->j.Json {return j.array(ids.map(fn(id)=>j.text(id)));}
fn has(names:List<String>,key:String)->Bool {return a.slot(names,key)<length(names);}
fn unique(ids:List<String>)->Bool {return packs.distinct(ids.map(fn(id)=>a.slot(ids,id)));}
fn validName(id:String)->Bool {return sheets.validName(a.bytes(id).map(fn(c)=>f64_from_u32(c)));}
fn known(ids:List<String>,keys:List<String>)->Bool {return length(keys.filter(fn(k)=>!has(ids,k)))==0;}
fn set(row:j.Json,key:String,value:j.Json)->j.Json {return d.overlay(row,[d.member(key,value)]);}
fn optional(row:j.Json,key:String,value:j.Json,include:Bool)->j.Json {return if include {set(row,key,value)} else {row};}
fn defaults(row:j.Json,key:String,value:j.Json)->j.Json {return if d.has(row,key) {d.get(row,key)} else {value};}
fn hex(color:u32)->String {
    var word:u32=color;
    var result:String="";
    for i in 0..6 {
        let c=rem_or(word,16,0);
        result=string_concat(string_slice("0123456789abcdef",c,c+1).fold(fn(v)=>v,fn(e)=>""),result);
        word=quot_or(word,16,0);
    }
    return string_concat("#",result);
}
fn slot(i:u32)->String {return string_concat("slot-",d.token(f64_from_u32(i)));}
fn swatch(id:String,color:f64,labels:j.Json,locks:List<String>)->j.Json {
    let row=j.object([text("id",id),text("color",hex(assets.word(color)))]);
    let named=optional(row,"label",d.get(labels,id),d.has(labels,id));
    return optional(named,"locked",j.boolean(true),has(locks,id));
}
fn ramp(row:j.Json,ids:List<String>)->Bool {
    let keys=f.strings(d.get(row,"swatches"));
    return a.only(row,["id","label","swatches"]) && validName(d.text(row,"id")) &&
        (!d.has(row,"label") || !props.blank(d.text(row,"label"))) && length(keys)>=2 && unique(keys) && known(ids,keys);
}
fn build(colors:List<f64>,ids:List<String>,labels:j.Json,locks:List<String>,ramps:j.Json)->d.View {
    if length(colors)==0 || length(colors)>256 || length(ids.filter(fn(id)=>!validName(id)))>0 ||
        length(d.fields(labels).filter(fn(row)=>props.blank(f.string(row.value))))>0 ||
        length(colors.filter(fn(n)=>!is_finite(n) || n<0f64 || n>16777215f64 || floor(n)!=n))>0 {
        return f.fail("A pixel palette needs 1–256 ordered RGB swatches with IDs, optional names and locks");
    }
    if !unique(ids) {return f.fail("Pixel swatch IDs must be unique");}
    let entries=a.items(ramps);
    if !a.array(ramps) || length(entries)>255 || !unique(f.ids(entries)) || length(entries.filter(fn(row)=>!ramp(row,ids)))>0 {
        return f.fail("Palette ramps need unique IDs and at least two distinct, existing swatches in order");
    }
    let rows=colors.map_indexed(fn(i)=>fn(color)=>swatch(ids.at_or(i,""),color,labels,locks));
    return f.ok(j.object([text("format","ink-studio/pixel-palette"),d.member("version",j.number("1")),d.member("swatches",j.array(rows)),d.member("ramps",ramps)]));
}
pub fn namedPalette(source:j.Json)->d.View {
    if !a.array(d.get(source,"palette")) {return f.fail("A named tileset palette needs an indexed image");}
    let colors=f.vector(source,"palette");
    let metadata=d.get(source,"paletteMetadata");
    let names=defaults(metadata,"swatchIds",j.array(colors.map_indexed(fn(i)=>fn(v)=>j.text(slot(i)))));
    let ids=f.strings(names);
    let labels=props.mapAt(metadata,"swatchLabels");
    let locked=defaults(metadata,"lockedSwatches",j.array([]));
    let locks=f.strings(locked);
    if !a.array(names) || length(ids)!=length(colors) || !d.object(labels) || !known(ids,props.keys(labels)) ||
        !a.array(locked) || !unique(locks) || !known(ids,locks) {
        return f.fail("Stamp palette names and locks must refer to existing swatch IDs");
    }
    return build(colors,ids,labels,locks,defaults(metadata,"ramps",j.array([])));
}
pub fn paletteMetadata(palette:j.Json)->j.Json {
    let rows=f.values(palette,"swatches");
    let labels=rows.filter(fn(v)=>d.has(v,"label")).map(fn(v)=>d.member(d.text(v,"id"),d.get(v,"label")));
    let locked=f.ids(rows.filter(fn(v)=>d.get(v,"locked")==j.boolean(true)));
    let base=j.object([d.member("swatchIds",strings(f.ids(rows)))]);
    let named=optional(base,"swatchLabels",j.object(labels),length(labels)>0);
    let meta=optional(named,"lockedSwatches",strings(locked),length(locked)>0);
    return optional(meta,"ramps",d.get(palette,"ramps"),length(f.values(palette,"ramps"))>0);
}
fn suffix(stem:String,i:u32)->String {
    let tail=string_concat("-",d.token(f64_from_u32(i+2)));
    let n=64-string_byte_len(tail);
    let head=if string_byte_len(stem)>n {string_slice(stem,0,n).fold(fn(v)=>v,fn(e)=>"")} else {stem};
    return string_concat(head,tail);
}
pub fn appendSwatch(metadata:j.Json,preferred:Option<String>)->j.Json {
    let ids=f.strings(d.get(metadata,"swatchIds"));
    let stem=preferred.fold(fn(v)=>v,fn(unit)=>slot(length(ids)));
    let key=repeat_until(length(ids),stem,fn(v)=>!has(ids,v),fn(i)=>fn(v)=>suffix(stem,i));
    return set(metadata,"swatchIds",strings(ids.concat([key])));
}
