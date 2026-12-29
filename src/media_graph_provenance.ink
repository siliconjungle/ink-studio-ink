module Studio.MediaGraphProvenance;
import "std:json" as j;
import "media_graph_records.ink" as v;
import "media_graph_sample.ink" as sample;
import "portauthor_document.ink" as d;
import "portauthor_json.ink" as data;

pub fn traceKeys()->List<String> {return ["target","chain","inputs","assets"];}
fn editDocument(entry:j.Json,markers:j.Json)->Result<j.Json,String> {
    let source=j.object(v.keep(entry,["id","sampleRate","channels","frames","asset"]));
    return sample.original(source,markers);
}
fn validField(pair:j.Member)->Bool {
    let k=pair.key;
    let x=pair.value;
    if k=="version" {return d.number(x)==1f64;}
    if k=="take" {return v.inSet(v.string(x),["dry","wet"]);}
    if k=="seed" {return v.integer(d.number(x),-9007199254740991f64,9007199254740991f64);}
    if k=="time" {return is_finite(d.number(x));}
    if k=="projectHash" {return v.hash(v.string(x));}
    if k=="chain" {return v.isArray(x) && length(v.items(x))<=2000;}
    if k=="markers" {return true;}
    return v.inSet(k,["target","inputs","assets"]) && d.object(x);
}
fn valid(raw:j.Json)->Bool {
    let fields=d.fields(raw);
    let names=fields.map(fn(pair)=>pair.key);
    return foldl(["version","take","seed","time"],true,fn(k)=>fn(ok)=>ok && v.inSet(k,names)) &&
        foldl(fields,true,fn(pair)=>fn(ok)=>ok && validField(pair));
}
// Visit each field separately. A large trace then stays out of the
// traversal stack while another field's nested data is being validated.
fn inspect(pair:j.Member,previous:Result<f64,String>)->Result<f64,String> {
    let before=previous?;
    let x=data.cloneAt(pair.value,string_concat("$.",pair.key))?;
    return Ok(before+v.quoted(pair.key)+2f64+v.jsonSize(x));
}
pub fn metadata(raw:j.Json,entry:j.Json)->Result<j.Json,String> {
    if !valid(raw) {return Err("Invalid audio print provenance");}
    // One opening brace plus an extra comma per field in place of the
    // closing brace gives the exact size for this nonempty record.
    let start:Result<f64,String>=Ok(1f64);
    let size=foldl(d.fields(raw),start,fn(pair)=>fn(prev)=>inspect(pair,prev))?;
    if size>2000000f64 {return Err("Audio print provenance exceeds its JSON budget");}
    let doc=editDocument(entry,d.get(raw,"markers"))?;
    return Ok(d.overlay(raw,[d.member("markers",d.get(doc,"markers"))]));
}
pub fn edit(entry:j.Json)->Result<j.Json,String> {
    return editDocument(entry,d.get(d.get(entry,"print"),"markers"));
}
