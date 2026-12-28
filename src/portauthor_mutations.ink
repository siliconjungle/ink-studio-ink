module StudioAuthorMutations;
import "portauthor_json.ink" as safe;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_records.ink" as r;

// Only a pair of objects descends. A list, scalar or null replaces the
// whole field. Returning through a stack keeps deep patches independent
// of the evaluator's call depth and preserves key order.
record Frame {value:j.Json,changes:List<j.Member>,cursor:u32,}
record Work {current:Frame,parents:List<Frame>,}
fn frame(value:j.Json,updates:j.Json)->Frame {return Frame{value:value,changes:d.fields(updates),cursor:0};}
fn pending(row:Frame)->j.Member {return row.changes.at_or(row.cursor,d.member("",j.null()));}
fn replace(row:Frame,v:j.Json)->Frame {
    let value=d.overlay(row.value,[d.member(pending(row).key,v)]);
    return Frame{..row,value:value,cursor:row.cursor+1};
}
fn step(w:Work)->Work {
    let f=w.current;
    let n=length(w.parents);
    if f.cursor==length(f.changes) {
        let parent=w.parents.at_or(n-1,f);
        return Work{current:replace(parent,f.value),parents:w.parents.take(n-1)};
    }
    let next=pending(f);
    let prior=d.get(f.value,next.key);
    if d.object(prior) && d.object(next.value) {
        return Work{current:frame(prior,next.value),parents:w.parents.concat([f])};
    }
    return Work{..w,current:replace(f,next.value)};
}
fn combine(before:j.Json,patch:j.Json)->j.Json {
    let start=Work{current:frame(before,patch),parents:[]};
    let done=repeat_until(4294967295,start,fn(w)=>length(w.parents)==0 && w.current.cursor==length(w.current.changes),
        fn(i)=>fn(w)=>step(w));
    return done.current.value;
}
pub fn merge(before:j.Json,patch:j.Json)->Result<j.Json,String> {
    let base=safe.clone(before)?;
    let fields=safe.clone(patch)?;
    return Ok(combine(base,fields));
}
fn without(row:j.Json,key:String)->j.Json {return j.object(d.fields(row).filter(fn(pair)=>pair.key!=key));}
fn fail(s:d.Editor,reason:String)->d.Editor {return d.Editor{..s,error:reason};}
fn write(s:d.Editor,label:String,metadata:List<j.Member>,upserts:List<j.Member>)->d.Editor {
    let draft=if s.label=="" {d.begin(s,label)} else {s};
    let staged=d.stage(draft,d.Patch{metadata:metadata,upserts:upserts,removed:[]});
    return if s.label=="" {d.commit(staged)} else {staged};
}
fn identity(patch:j.Json)->String {
    let keys=["id","type","seed","derived"].filter(fn(key)=>d.has(patch,key));
    if length(keys)>0 {return string_concat("Cannot update identity field: ",keys.at_or(0,""));}
    return "";
}
fn changed(entity:j.Json,patch:j.Json)->j.Json {
    let next=combine(entity,patch);
    if !d.object(d.get(entity,"derived")) {return next;}
    let prior=combine(d.get(entity,"overrides"),d.get(patch,"overrides"));
    let overrides=combine(prior,without(patch,"overrides"));
    return d.overlay(next,[d.member("overrides",overrides)]);
}
pub fn update(s:d.Editor,id:String,patch:j.Json)->d.Editor {
    let entity=d.get(d.get(s.current,"entities"),id);
    if entity==j.null() {return fail(s,string_concat("Unknown entity: ",id));}
    let unsafe=safe.check(patch);
    if unsafe!="" {return fail(s,unsafe);}
    let issue=identity(patch);
    if issue!="" {return fail(s,issue);}
    return write(s,string_concat("Edit ",id),[],[d.member(id,changed(entity,patch))]);
}
pub fn promote(s:d.Editor,id:String,patch:j.Json)->d.Editor {
    let entities=d.get(s.current,"entities");
    let entity=d.get(entities,id);
    if entity==j.null() {return fail(s,string_concat("Unknown entity: ",id));}
    let child=d.get(entity,"derived");
    if !d.object(child) {return s;}
    let unsafe=safe.check(patch);
    if unsafe!="" {return fail(s,unsafe);}
    let issue=identity(patch);
    if issue!="" {return fail(s,issue);}
    let slot=d.slot(d.text(child,"rule"),d.text(child,"key"));
    let owner=d.suppression(entities,d.text(child,"owner"),slot,false);
    let independent=d.overlay(without(entity,"derived"),[d.member("overrides",j.object([]))]);
    return write(s,"Promote generated detail",[],owner.concat([d.member(id,combine(independent,patch))]));
}
pub fn setStyle(s:d.Editor,id:String,style:j.Json)->d.Editor {
    if !r.named(id) {return fail(s,"Invalid style id");}
    let styles=d.overlay(d.get(s.current,"styles"),[d.member(id,style)]);
    return write(s,string_concat("Set style ",id),[d.member("styles",styles)],[]);
}
pub fn removeStyle(s:d.Editor,id:String)->d.Editor {
    let styles=without(d.get(s.current,"styles"),id);
    return write(s,string_concat("Remove style ",id),[d.member("styles",styles)],[]);
}
pub fn setEnvironment(s:d.Editor,patch:j.Json)->d.Editor {
    let environment=combine(d.get(s.current,"environment"),patch);
    return write(s,"Edit environment",[d.member("environment",environment)],[]);
}
