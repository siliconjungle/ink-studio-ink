module Studio.MediaGraphSampleEdit;
import "std:json" as j;
import "media_graph_records.ink" as v;
import "media_graph_sample.ink" as sample;
import "portauthor_document.ink" as d;
import "js_math.ink" as m;
import "js_number.ink" as number;

// Each operation sees the previous edits. Check collisions in source
// positions and the total crossfade budget after the last operation,
// allowing swaps and a temporarily short clip inside one transaction.
record Draft {frames:f64,rate:f64,markers:List<j.Json>,clips:List<j.Json>,joins:List<j.Json>,}
fn replace(rows:List<j.Json>,i:u32,x:j.Json)->List<j.Json> {
    return rows.take(i).concat([x]).concat(rows.drop(i+1));
}
fn add(s:Draft,row:j.Json)->Result<Draft,String> {
    if length(s.markers)>=4096 || sample.locate(s.markers,v.key(row))<length(s.markers) {
        return Err("Sample marker already exists or exceeds the marker budget");
    }
    if !sample.marker(row,s.frames) {return Err("Invalid sample marker");}
    return Ok(Draft{..s,markers:s.markers.concat([sample.marked(row)])});
}
fn splitPoint(op:j.Json,name:String,fallback:f64)->f64 {
    return if d.get(op,name)==j.null() {fallback} else {v.value(op,name)};
}
fn splitMarker(hit:j.Json,op:j.Json,kind:String,at:f64)->j.Json {
    let name=v.key(hit);
    let prefix=string_slice(name,0,43).fold(fn(x)=>x,fn(e)=>name);
    let id=d.get(op,string_concat(kind,"Id"));
    let generated=j.text(string_concat(prefix,string_concat("-",kind)));
    return j.object([d.member("id",if id==j.null() {generated} else {id}),v.str("kind",kind),v.num("at",at)]);
}
fn splitHit(s:Draft,op:j.Json,i:u32,hit:j.Json)->Result<Draft,String> {
    let start=v.value(hit,"at");
    let after=s.markers.map(fn(x)=>v.value(x,"at")).filter(fn(x)=>x>start);
    let end=foldl(after,s.frames,fn(x)=>fn(limit)=>m.min(x,limit));
    let width=end-start;
    let body=splitPoint(op,"body",start+m.max(1f64,m.min(number.round(0.012f64*s.rate),floor(width/3f64))));
    let tail=splitPoint(op,"tail",start+m.max(body-start+1f64,floor(width*0.7f64)));
    if !v.integer(body,start+1f64,end-2f64) || !v.integer(tail,body+1f64,end-1f64) {
        return Err("Attack, body and tail need three nonempty ranges");
    }
    let marked=replace(s.markers,i,d.overlay(hit,[v.str("kind","attack")]));
    let next=add(Draft{..s,markers:marked},splitMarker(hit,op,"body",body))?;
    return add(next,splitMarker(hit,op,"tail",tail));
}
fn marker(s:Draft,op:j.Json,code:String)->Result<Draft,String> {
    if code=="add" {
        if !v.only(op,["op","id","at","kind","label"]) {return Err("Invalid add marker edit");}
        return add(s,v.omit(op,["op"]));
    }
    let i=sample.locate(s.markers,v.key(op));
    if code=="delete" {
        if !v.only(op,["op","id"]) || i>=length(s.markers) {return Err("Unknown marker to delete");}
        return Ok(Draft{..s,markers:s.markers.take(i).concat(s.markers.drop(i+1))});
    }
    if code=="move" && (!v.only(op,["op","id","at"]) || !v.integer(v.value(op,"at"),0f64,s.frames-1f64)) {
        return Err("Invalid move marker edit");
    }
    if code=="splitHit" && !v.only(op,["op","id","body","tail","bodyId","tailId"]) {return Err("Invalid hit split");}
    if i>=length(s.markers) {return Err(string_concat("Unknown sample marker ",v.key(op)));}
    let current=s.markers.at_or(i,j.null());
    if code=="splitHit" {return splitHit(s,op,i,current);}
    let moved=d.overlay(current,[d.member("at",d.get(op,"at"))]);
    return Ok(Draft{..s,markers:replace(s.markers,i,moved)});
}
fn assembleClip(row:j.Json,slices:List<j.Json>,frames:f64)->Result<j.Json,String> {
    if v.only(row,["id","slice","reverse"]) && d.has(row,"slice") {
        let name=d.text(row,"slice");
        let cut=slices.at_or(sample.locate(slices,name),j.null());
        if cut==j.null() {return Err(string_concat("Unknown source slice ",name));}
        let filled=d.overlay(row,v.keep(cut,["from","to"]));
        if !sample.clip(filled,frames) {return Err("Invalid sample clip range");}
        return Ok(sample.clipped(filled));
    }
    if !sample.clip(row,frames) {return Err("Invalid sample clip range");}
    return Ok(sample.clipped(row));
}
fn assemble(s:Draft,op:j.Json)->Result<Draft,String> {
    let rows=v.rows(op,"clips");
    if !v.only(op,["op","clips"]) || length(rows)==0 || length(rows)>512 {return Err("Assembly needs one to 512 clips");}
    let slices=sample.regions(s.markers,s.frames);
    let parts=rows.map(fn(row)=>assembleClip(row,slices,s.frames));
    let errors=parts.map(fn(r)=>r.fold(fn(x)=>"",fn(e)=>e)).filter(fn(e)=>e!="");
    if length(errors)>0 {return Err(errors.at_or(0,""));}
    return Ok(Draft{..s,clips:parts.map(fn(r)=>r.fold(fn(x)=>x,fn(e)=>j.null())),joins:[]});
}
fn changeClip(row:j.Json,op:j.Json,code:String,frames:f64)->Result<j.Json,String> {
    let reverse=d.get(row,"reverse")==j.boolean(true);
    if code=="reverse" {return Ok(d.overlay(row,[v.flag("reverse",!reverse)]));}
    let a=v.value(row,"from");
    let b=v.value(row,"to");
    if code=="slip" {
        let shift=v.value(op,"frames");
        if !v.integer(shift,-a,frames-b) {return Err("Slip moves the clip outside its source");}
        return Ok(d.overlay(row,[v.num("from",a+shift),v.num("to",b+shift)]));
    }
    let head=v.read(op,"head",0f64);
    let tail=v.read(op,"tail",0f64);
    if !v.integer(head,0f64,b-a-1f64) || !v.integer(tail,0f64,b-a-head-1f64) {return Err("Trim must leave a nonempty clip");}
    return Ok(d.overlay(row,[v.num("from",a+choose(reverse,tail,head)),v.num("to",b-choose(reverse,head,tail))]));
}
fn adjust(s:Draft,op:j.Json,code:String)->Result<Draft,String> {
    if code=="reverse" && !v.only(op,["op","id"]) {return Err("Invalid clip reverse");}
    if code=="trim" && !v.only(op,["op","id","head","tail"]) {return Err("Invalid clip trim");}
    if code=="slip" && !v.only(op,["op","id","frames"]) {return Err("Invalid clip slip");}
    let i=sample.locate(s.clips,v.key(op));
    if i>=length(s.clips) {return Err(string_concat("Unknown sample clip ",v.key(op)));}
    let replacement=changeClip(s.clips.at_or(i,j.null()),op,code,s.frames)?;
    return Ok(Draft{..s,clips:replace(s.clips,i,replacement)});
}
fn crossfade(s:Draft,op:j.Json)->Result<Draft,String> {
    let frames=v.value(op,"frames");
    let curve=sample.curve(op);
    if !v.only(op,["op","left","right","frames","curve"]) || !v.integer(frames,0f64,s.frames) ||
        !v.inSet(v.string(curve),["linear","equal-power"]) {return Err("Invalid crossfade edit");}
    let left=d.text(op,"left");
    let right=d.text(op,"right");
    let next=sample.locate(s.clips,left)+1;
    if next>=length(s.clips) || v.key(s.clips.at_or(next,j.null()))!=right {
        return Err("A join needs adjacent clips in playback order");
    }
    let kept=s.joins.filter(fn(x)=>d.text(x,"left")!=left || d.text(x,"right")!=right);
    let join=j.object([v.str("left",left),v.str("right",right),v.num("frames",frames),d.member("curve",curve)]);
    return Ok(Draft{..s,joins:if frames>0f64 {kept.concat([join])} else {kept}});
}
fn step(before:Result<Draft,String>,op:j.Json)->Result<Draft,String> {
    let s=before?;
    let code=d.text(op,"op");
    if v.inSet(code,["add","move","delete","splitHit"]) {return marker(s,op,code);}
    if code=="assemble" {return assemble(s,op);}
    if code=="crossfade" {return crossfade(s,op);}
    if v.inSet(code,["trim","slip","reverse"]) {return adjust(s,op,code);}
    return Err("Unknown sample edit operation");
}
pub fn edit(previous:j.Json,operations:List<j.Json>)->Result<j.Json,String> {
    let base=sample.validate(previous)?;
    if length(operations)>512 {return Err("Sample edit needs up to 512 operations");}
    let s=d.get(base,"source");
    let start:Result<Draft,String>=Ok(Draft{frames:v.value(s,"frames"),rate:v.value(s,"sampleRate"),
        markers:v.rows(base,"markers"),clips:v.rows(base,"clips"),joins:v.rows(base,"joins")});
    let next=foldl(operations,start,fn(op)=>fn(before)=>step(before,op))?;
    return sample.validate(sample.document(s,next.markers,next.clips,next.joins));
}
pub fn editSample(source:j.Json,edits:List<j.Json>)->Result<sample.Output,String> {
    let value=edit(source,edits)?;
    return Ok(sample.Output{value:value});
}
