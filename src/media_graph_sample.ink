module Studio.MediaGraphSample;
import "std:json" as j;
import "media_graph_records.ink" as v;
import "portauthor_document.ink" as d;
import "portmedia_samples.ink" as kernel;

// A document keeps the authored names, labels and strength values. The
// compact playback plan references its normalized rows with one-based
// clip indices and marker indices starting at two (one means leading).
record Project {value:j.Json,source:j.Json,plan:kernel.Doc,}
record Output {value:j.Json,}
pub fn sourceInfo(s:j.Json)->Result<j.Json,String> {
    let channels=v.value(s,"channels");
    if !v.only(s,["id","asset","sampleRate","channels","frames"]) || !v.id(v.key(s)) ||
        !v.integer(v.value(s,"sampleRate"),1f64,768000f64) || !v.integer(channels,1f64,64f64) ||
        !v.integer(v.value(s,"frames"),1f64,32000000f64/channels) || (d.has(s,"asset") && !v.hash(d.text(s,"asset"))) {
        return Err("Invalid sample edit source");
    }
    return Ok(s);
}
fn kind(row:j.Json)->String {
    return if d.get(row,"kind")==j.null() {"slice"} else {d.text(row,"kind")};
}
pub fn marker(row:j.Json,frames:f64)->Bool {
    let strength=v.read(row,"strength",0f64);
    return v.only(row,["id","at","kind","label","strength"]) && v.id(v.key(row)) && v.key(row)!="leading" &&
        v.integer(v.value(row,"at"),0f64,frames-1f64) && v.inSet(kind(row),["slice","attack","body","tail"]) &&
        v.optionalText(row,"label",128) && is_finite(strength) && strength>=0f64;
}
pub fn marked(row:j.Json)->j.Json {
    return j.object([v.str("id",v.key(row)),d.member("at",d.get(row,"at")),
        d.member("kind",v.field(row,"kind",j.text("slice")))].concat(v.keep(row,["label","strength"])));
}
pub fn clip(row:j.Json,frames:f64)->Bool {
    let start=v.value(row,"from");
    return v.only(row,["id","from","to","reverse","slice"]) && v.id(v.key(row)) &&
        v.integer(start,0f64,frames-1f64) && v.integer(v.value(row,"to"),start+1f64,frames) &&
        (!d.has(row,"reverse") || v.boolean(d.get(row,"reverse"))) &&
        (!d.has(row,"slice") || v.id(d.text(row,"slice")));
}
pub fn clipped(row:j.Json)->j.Json {
    return j.object([v.str("id",v.key(row)),d.member("from",d.get(row,"from")),d.member("to",d.get(row,"to")),
        v.flag("reverse",d.get(row,"reverse")==j.boolean(true))].concat(v.keep(row,["slice"])));
}
pub fn curve(row:j.Json)->j.Json {
    return if d.get(row,"curve")==j.null() {j.text("linear")} else {d.get(row,"curve")};
}
fn join(row:j.Json,frames:f64)->Bool {
    return v.only(row,["left","right","frames","curve"]) && v.integer(v.value(row,"frames"),1f64,frames) &&
        v.inSet(v.string(curve(row)),["linear","equal-power"]);
}
pub fn locate(rows:List<j.Json>,name:String)->u32 {
    let n=length(rows);
    return repeat_until(n,n,fn(i)=>i<n,fn(i)=>fn(previous)=>if v.key(rows.at_or(i,j.null()))==name {i} else {previous});
}
fn edge(row:j.Json,clips:List<j.Json>)->kernel.Join {
    return kernel.Join{left:locate(clips,d.text(row,"left"))+1,right:locate(clips,d.text(row,"right"))+1,
        frames:v.index(row,"frames"),power:curve(row)==j.text("equal-power")};
}
fn section(i:u32,row:j.Json)->kernel.Clip {
    return kernel.Clip{id:i+1,from:v.index(row,"from"),to:v.index(row,"to"),reverse:d.get(row,"reverse")==j.boolean(true),slice:0};
}
fn mark(i:u32,row:j.Json)->kernel.Mark {
    return kernel.Mark{id:i+2,at:v.index(row,"at"),meta:i,attack:kind(row)=="attack"};
}
pub fn ordered(markers:List<j.Json>)->List<j.Json> {
    let sorted=kernel.ordered(markers.map_indexed(fn(i)=>fn(row)=>mark(i,row)));
    return sorted.map(fn(x)=>markers.at_or(x.meta,j.null()));
}
fn validHeader(raw:j.Json)->Bool {
    return v.only(raw,["format","version","source","markers","clips","joins"]) &&
        d.text(raw,"format")=="ink-studio/sample-edit" && v.value(raw,"version")==1f64 &&
        v.isArray(d.get(raw,"markers")) && length(v.rows(raw,"markers"))<=4096 &&
        v.isArray(d.get(raw,"clips")) && length(v.rows(raw,"clips"))>=1 && length(v.rows(raw,"clips"))<=512 &&
        v.isArray(d.get(raw,"joins")) && length(v.rows(raw,"joins"))<length(v.rows(raw,"clips"));
}
fn issue(n:u32)->String {
    return ["","Markers need unique IDs and source frames","Clip IDs must be unique","Invalid sample crossfade",
        "A join needs adjacent clips in playback order","Crossfades overlap or exceed a clip",
        "Sample edit exceeds the output PCM budget"].at_or(n,"Invalid sample edit document");
}
pub fn document(s:j.Json,markers:List<j.Json>,clips:List<j.Json>,joins:List<j.Json>)->j.Json {
    return j.object([v.str("format","ink-studio/sample-edit"),v.whole("version",1),d.member("source",s),
        v.entries("markers",markers),v.entries("clips",clips),v.entries("joins",joins)]);
}
fn prepared(s:j.Json,marks:List<j.Json>,clips:List<j.Json>,joins:List<j.Json>)->Result<Project,String> {
    let sorted=ordered(marks);
    let plan=kernel.Doc{markers:sorted.map_indexed(fn(i)=>fn(row)=>mark(i,row)),
        clips:clips.map_indexed(fn(i)=>fn(row)=>section(i,row)),joins:joins.map(fn(row)=>edge(row,clips))};
    let state=kernel.validate(plan,v.index(s,"channels"));
    if state.issue!=0 {return Err(issue(state.issue));}
    let result=document(s,sorted.map(fn(row)=>marked(row)),clips.map(fn(row)=>clipped(row)),
        joins.map(fn(row)=>d.overlay(row,[d.member("curve",curve(row))])));
    return Ok(Project{source:s,value:result,plan:state.doc});
}
pub fn project(raw:j.Json)->Result<Project,String> {
    if !validHeader(raw) {return Err("Invalid sample edit document");}
    let s=sourceInfo(d.get(raw,"source"))?;
    let n=v.value(s,"frames");
    let marks=v.rows(raw,"markers");
    let clips=v.rows(raw,"clips");
    let joins=v.rows(raw,"joins");
    if !foldl(marks,true,fn(x)=>fn(ok)=>ok && marker(x,n)) {return Err("Invalid sample marker");}
    if !foldl(clips,true,fn(x)=>fn(ok)=>ok && clip(x,n)) {return Err("Invalid sample clip range");}
    if !v.distinct(marks.map(fn(row)=>v.key(row))) {return Err(issue(1));}
    if !v.distinct(clips.map(fn(row)=>v.key(row))) {return Err(issue(2));}
    if !foldl(joins,true,fn(x)=>fn(ok)=>ok && join(x,n)) {return Err(issue(3));}
    return prepared(s,marks,clips,joins);
}
pub fn validate(raw:j.Json)->Result<j.Json,String> {
    let p=project(raw)?;
    return Ok(p.value);
}
pub fn original(s:j.Json,markers:j.Json)->Result<j.Json,String> {
    let whole=j.object([v.str("id","original"),v.whole("from",0),d.member("to",d.get(s,"frames"))]);
    if !v.isArray(markers) {return Err("Invalid sample edit document");}
    return validate(document(s,v.items(markers),[whole],[]));
}
pub fn regions(markers:List<j.Json>,frames:f64)->List<j.Json> {
    let sorted=ordered(markers);
    let first=sorted.at_or(0,j.null());
    let start=j.object([v.str("id","leading"),v.whole("at",0),v.str("kind","slice")]);
    let cuts=if v.value(first,"at")==0f64 {sorted} else {[start].concat(sorted)};
    return cuts.map_indexed(fn(i)=>fn(row)=>d.overlay(v.omit(row,["at"]),[d.member("from",d.get(row,"at")),
        v.num("to",v.read(cuts.at_or(i+1,j.null()),"at",frames))]));
}
