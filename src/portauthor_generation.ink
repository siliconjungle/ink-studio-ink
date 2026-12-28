module StudioAuthorGeneration;
import "portauthor_json.ink" as safe;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_records.ink" as r;
import "portauthor_references.ink" as refs;
import "portauthor_mutations.ink" as edit;

record Rule {owner:String,rule:String,style:j.Json,suppressed:j.Json,}
record Generation {snapshot:j.Json,ids:List<String>,error:String,}
record Generated {editor:d.Editor,ids:List<String>,}
fn fail(source:j.Json,reason:String)->Generation {return Generation{snapshot:source,ids:[],error:reason};}
fn plain(name:String,value:String)->j.Member {return d.member(name,j.text(value));}
fn contains(names:List<String>,id:String)->Bool {return refs.slot(names,id)<length(names);}
fn active(value:j.Json)->Bool {
    return value!=j.null() && value!=j.boolean(false) && value!=j.text("") && d.number(value)!=0f64;
}
fn keyText(spec:j.Json)->String {
    if !d.has(spec,"key") {return "undefined";}
    let value=d.get(spec,"key");
    if value==j.null() {return "null";}
    if value==j.boolean(true) {return "true";}
    if value==j.boolean(false) {return "false";}
    if refs.string(value) {return d.text(spec,"key");}
    return j.as_number(value).fold(fn(n)=>n,fn(e)=>"[object Object]");
}
fn child(source:j.Json,rule:Rule,spec:j.Json,id:String,old:j.Json)->j.Json {
    let derived=j.object([plain("owner",rule.owner),plain("rule",rule.rule),plain("key",d.text(spec,"key"))]);
    let defaults=j.object([plain("parent",rule.owner),d.member("styleRef",rule.style)]);
    let fields=d.overlay(defaults,d.fields(edit.without(spec,"key")));
    let options=d.overlay(fields,[d.member("derived",derived)]);
    let built=d.buildRecord(source,d.text(spec,"type"),id,d.fields(options));
    if old==j.null() {return built;}
    let overrides=d.get(old,"overrides");
    return d.overlay(edit.combine(built,overrides),[d.member("overrides",overrides),d.member("seed",d.get(old,"seed"))]);
}
fn status(rule:Rule,key:String,seen:List<String>,old:j.Json)->u32 {
    let suppressed=d.get(rule.suppressed,d.slot(rule.rule,key));
    return r.generation(key,contains(seen,key),active(suppressed),old!=j.null(),active(d.get(old,"derived")));
}
fn obsolete(rule:Rule,wanted:List<String>,row:j.Member)->r.Generated {
    let derived=d.get(row.value,"derived");
    return r.Generated{owner:d.text(derived,"owner")==rule.owner,rule:d.text(derived,"rule")==rule.rule,wanted:contains(wanted,row.key)};
}
fn prune(entities:j.Json,rule:Rule,wanted:List<String>)->j.Json {
    let rows=d.fields(entities);
    let roots=r.obsolete(rows.map(fn(row)=>obsolete(rule,wanted,row)));
    if length(roots)==0 {return entities;}
    let doomed=r.cascade(rows.map(fn(row)=>d.links(rows,row.value)),roots);
    let ids=doomed.map(fn(i)=>rows.at_or(i,d.member("",j.null())).key);
    return j.object(rows.filter(fn(row)=>!contains(ids,row.key)));
}
fn generate(source:j.Json,rule:Rule,specs:List<j.Json>)->Generation {
    var entities:j.Json=d.get(source,"entities");
    var seen:List<String>=[];
    var ids:List<String>=[];
    var error:String="";
    for spec in specs {
        if error=="" {error=safe.check(spec);}
        if error=="" {
            let key=d.text(spec,"key");
            let id=r.derived(rule.owner,rule.rule,key);
            let old=d.get(entities,id);
            let mode=status(rule,key,seen,old);
            if mode==0 {error=string_concat("Missing or duplicate generated key: ",keyText(spec));}
            if mode>=2 {
                if !r.named(d.text(spec,"type")) {error="Entity type must be a non-empty string";}
                else {
                    let row=child(source,rule,spec,id,old);
                    entities=d.overlay(entities,[d.member(id,row)]);
                    ids=ids.concat([id]);
                }
            }
            seen=seen.concat([key]);
        }
    }
    if error!="" {return fail(source,error);}
    let result=d.overlay(source,[d.member("entities",prune(entities,rule,ids))]);
    return Generation{snapshot:result,ids:ids,error:""};
}
fn run(source:j.Json,id:String,name:String,specs:j.Json)->Generation {
    let owner=d.get(d.get(source,"entities"),id);
    if owner==j.null() {return fail(source,string_concat("Unknown entity: ",id));}
    if !r.named(name) || !refs.array(specs) {return fail(source,"A generation rule needs a name and child specifications");}
    let settings=Rule{owner:id,rule:name,style:d.get(owner,"styleRef"),suppressed:d.get(d.get(owner,"overrides"),"suppressed")};
    return generate(source,settings,refs.items(specs));
}
// Jobs share their working set. Validate the graph only after all jobs,
// allowing a generated child to reference a later job in the same batch.
pub fn projectDerived(source:j.Json,jobs:j.Json)->d.View {
    let before=d.documentView(source);
    if before.error!="" {return before;}
    if !refs.array(jobs) || length(refs.items(jobs))>256 {
        return d.View{snapshot:j.null(),error:"Derived projections need at most 256 jobs"};
    }
    var state:j.Json=source;
    var error:String="";
    for job in refs.items(jobs) {
        if error=="" {
            let owner=d.text(job,"owner");
            if !r.named(owner) {error="Derived projections need valid owners";}
            else {
                let next=run(state,owner,d.text(job,"rule"),d.get(job,"specs"));
                error=next.error;
                state=next.snapshot;
            }
        }
    }
    if error!="" {return d.View{snapshot:j.null(),error:error};}
    return d.documentView(state);
}
pub fn derive(s:d.Editor,owner:String,rule:String,specs:j.Json)->Generated {
    let next=run(s.current,owner,rule,specs);
    if next.error!="" {return Generated{editor:d.Editor{..s,error:next.error},ids:[]};}
    let draft=if s.label=="" {d.begin(s,string_concat("Generate ",rule))} else {s};
    let staged=d.Editor{..draft,current:next.snapshot,error:""};
    let result=if s.label=="" {d.commit(staged)} else {staged};
    return Generated{editor:result,ids:if result.error=="" {next.ids} else {[]}};
}
