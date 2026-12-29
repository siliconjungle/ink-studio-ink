module Studio.MediaGraphRevise;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_json.ink" as data;
import "portmedia_editorial.ink" as commands;
import "media_graph_records.ink" as v;
import "media_graph_editorial.ink" as edit;
import "media_graph_assets.ink" as bank;

// Changes run against an ordered private table. A take may be selected before
// it is inserted, and a range may be repaired later in the same transaction.
record Pending {rows:j.Json,missingFades:List<String>,}
record Output {value:j.Json,report:j.Json,}
fn property(target:j.Json,row:j.Json,command:commands.Edit)->j.Json {
    if command.erase {return v.omit(target,[command.field]);}
    return d.overlay(target,[d.member(command.field,d.get(row,command.source))]);
}
fn requireClipField(row:j.Json,op:String)->Result<Bool,String> {
    if op=="spot" && !v.only(row,["op","clip","spot"]) {return Err("Invalid spotting edit");}
    if op=="nudge" && (!v.only(row,["op","clip","offsetSamples"]) || !v.integer(v.value(row,"offsetSamples"),-1e9f64,1e9f64)) {
        return Err("Invalid clip sample offset");
    }
    if op=="take" && (!v.only(row,["op","clip","take"]) || !v.id(d.text(row,"take"))) {return Err("Invalid take selection");}
    if op=="fades" && !v.only(row,["op","clip","fades"]) {return Err("Invalid fade edit");}
    if op=="comp" && (!v.only(row,["op","clip","ranges"]) || !v.isArray(d.get(row,"ranges"))) {return Err("Invalid comp edit");}
    return Ok(true);
}
fn takeField(target:j.Json,row:j.Json,command:commands.Edit)->Result<j.Json,String> {
    let op=d.text(row,"op");
    if op=="trim" {
        if !v.only(row,["op","clip","take","fromSample","toSample"]) || (!d.has(row,"fromSample") && !d.has(row,"toSample")) {
            return Err("Invalid take trim");
        }
        return Ok(d.overlay(target,v.keep(row,["fromSample"]).concat(v.keep(row,["toSample"]))));
    }
    let value=d.get(row,command.source);
    let allowed=v.only(row,["op","clip","take",command.source]);
    if op=="handles" && (!allowed || !d.object(value)) {return Err("Invalid take handles");}
    if op=="transpose" && (!allowed || !v.range(d.number(value),-24f64,24f64)) {return Err("Invalid take transposition");}
    if (op=="slip-head" || op=="stretch-tail") && (!allowed || !d.has(row,command.source) || (value!=j.null() && !d.object(value))) {
        return Err(if op=="slip-head" {"Invalid head slip edit"} else {"Invalid tail stretch edit"});
    }
    return Ok(property(target,row,command));
}
fn change(clip:j.Json,row:j.Json,command:commands.Edit)->Result<j.Json,String> {
    let takes=d.get(clip,"takes");
    if command.action=="unknown" {return Err(string_concat("Unknown editorial edit ",d.text(row,"op")));}
    if command.action=="put-take" {
        let name=d.text(row,"take");
        if !v.only(row,["op","clip","take","source"]) || !v.id(name) || !d.object(d.get(row,"source")) || !d.object(takes) {
            return Err("Alternate edit needs a named take and source");
        }
        let source=data.clone(d.get(row,"source"))?;
        return Ok(d.overlay(clip,[d.member("takes",d.overlay(takes,[d.member(name,source)]))]));
    }
    if command.take {
        let name=v.string(v.coalesce(row,"take",d.get(clip,"take")));
        if !v.id(name) || !d.has(takes,name) {return Err("Unknown editorial take");}
        let source=takeField(d.get(takes,name),row,command)?;
        return Ok(d.overlay(clip,[d.member("takes",d.overlay(takes,[d.member(name,source)]))]));
    }
    let checked=requireClipField(row,d.text(row,"op"))?;
    return Ok(property(clip,row,command));
}
fn step(s:Pending,row:j.Json)->Result<Pending,String> {
    let op=d.text(row,"op");
    let zero=if op=="nudge" {v.value(row,"offsetSamples")==0f64} else {v.value(row,"semitones")==0f64};
    let empty=if op=="slip-head" {d.get(row,"slip")==j.null()} else {d.get(row,"tail")==j.null()};
    let cmd=commands.command(op,zero,empty);
    if cmd.action=="add-clip" {
        let raw=d.get(row,"clip");
        let id=v.key(raw);
        if !v.only(row,["op","clip"]) || !d.object(raw) || !v.id(id) || d.has(s.rows,id) {
            return Err("New editorial clip needs a unique ID");
        }
        let copy=data.clone(raw)?;
        return Ok(Pending{..s,rows:d.overlay(s.rows,[d.member(id,copy)])});
    }
    let name=d.text(row,"clip");
    if !d.has(s.rows,name) {return Err("Unknown editorial clip");}
    if cmd.action=="remove-clip" {
        if !v.only(row,["op","clip"]) {return Err("Invalid clip removal");}
        return Ok(Pending{rows:v.omit(s.rows,[name]),missingFades:s.missingFades.filter(fn(x)=>x!=name)});
    }
    let clip=change(d.get(s.rows,name),row,cmd)?;
    // An absent fade field differs from an explicit null default. Reject
    // missing data only if the final edit still leaves it unset.
    let remaining=if op=="fades" {s.missingFades.filter(fn(x)=>x!=name)} else {s.missingFades};
    let missing=if op=="fades" && !d.has(row,"fades") {remaining.concat([name])} else {remaining};
    return Ok(Pending{rows:d.overlay(s.rows,[d.member(name,clip)]),missingFades:missing});
}
fn transaction(session:j.Json,changes:j.Json)->Result<j.Json,String> {
    if !v.isArray(changes) || length(v.items(changes))>512 {return Err("Expected a bounded editorial edit list");}
    let base=data.clone(session)?;
    let rows=j.object(v.rows(base,"clips").map(fn(c)=>d.member(v.key(c),c)));
    let initial:Result<Pending,String>=Ok(Pending{rows:rows,missingFades:[]});
    let revised=foldl(v.items(changes),initial,fn(row)=>fn(s)=>s.fold(fn(x)=>step(x,row),fn(e)=>Err(e)))?;
    if length(revised.missingFades)>0 {return Err("Missing editorial fade data");}
    let clips=d.fields(revised.rows).map(fn(p)=>p.value);
    return data.clone(d.overlay(base,[v.entries("clips",clips)]));
}
pub fn revise(session:j.Json,assets:List<bank.Asset>,changes:j.Json)->Result<Output,String> {
    let previous=edit.compile(session,assets);
    let value=previous.fold(fn(plan)=>transaction(session,changes),fn(e)=>Err(e));
    return value.fold(fn(doc)=>edit.inspect(doc,assets).fold(fn(report)=>Ok(Output{value:doc,report:report}),fn(e)=>Err(e)),fn(e)=>Err(e));
}
pub fn reviseEditorial(source:j.Json,assets:List<bank.Asset>,edits:j.Json)->Result<Output,String> {
    return revise(source,assets,edits);
}
