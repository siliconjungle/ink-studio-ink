module StudioAuthorFamilies;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as a;
import "portauthor_packages.ink" as p;
import "portauthor_records.ink" as r;
import "portauthor_properties.ink" as props;
import "portauthor_selection.ink" as trim;

fn fail(error:String)->d.View {return d.View{snapshot:j.null(),error:error};}
fn ok(value:j.Json)->d.View {return d.View{snapshot:value,error:""};}
fn label(text:String,limit:u32)->String {
    let b=repeat_until(string_byte_len(text),trim.Bounds{first:0,end:0,units:0},fn(q)=>q.units>limit,fn(i)=>fn(q)=>trim.scan(text,i,q));
    return if b.end==0 || b.units>limit {""} else {string_slice(text,b.first,b.end).fold(fn(v)=>v,fn(e)=>"")};
}
fn string(value:j.Json)->String {return j.as_text(value).fold(fn(v)=>v,fn(e)=>"");}
fn strings(value:j.Json)->List<String> {return a.items(value).map(fn(v)=>string(v));}
fn ids(rows:List<j.Json>)->List<String> {return rows.map(fn(v)=>d.text(v,"id"));}
fn find(rows:List<j.Json>,id:String)->j.Json {return rows.at_or(a.slot(ids(rows),id),j.null());}
fn values(row:j.Json,key:String)->List<j.Json> {return a.items(d.get(row,key));}
fn number(row:j.Json,key:String)->f64 {return d.number(d.get(row,key));}
fn vector(row:j.Json,key:String)->List<f64> {return values(row,key).map(fn(v)=>d.number(v));}
fn fallback(value:j.Json,other:j.Json)->j.Json {
    return if value==j.null() || value==j.boolean(false) || value==j.text("") || d.number(value)==0f64 {other} else {value};
}
fn names(value:j.Json)->Bool {
    var valid:Bool=a.array(value);
    for key in strings(value) {valid=valid && r.named(key);}
    return valid;
}
fn socketError(sockets:j.Json,required:j.Json)->String {
    var error:String="";
    for pair in d.fields(sockets) {
        if error=="" && (!r.named(pair.key) || !p.socket(vector(pair.value,"p"),vector(pair.value,"dir"))) {
            error=string_concat("Invalid asset socket: ",pair.key);
        }
    }
    for key in strings(required) {
        if error=="" && !d.has(sockets,key) {error=string_concat("Family lacks its required socket: ",key);}
    }
    return error;
}
fn weighted(row:j.Json)->j.Json {
    return if d.has(row,"weight") {row} else {d.overlay(row,[d.member("weight",j.number("1"))])};
}
fn variant(row:j.Json,keys:List<String>)->p.Variant {
    let id=d.text(row,"id");
    return p.Variant{id:a.slot(keys,id),valid:r.named(id) && r.named(d.text(d.get(row,"recipe"),"type")),weight:number(row,"weight")};
}
fn family(row:j.Json)->d.View {
    let id=d.text(row,"id");
    if !r.named(id) || !r.named(d.text(row,"kind")) || !p.revision(number(row,"version")) {
        return fail("Asset family needs id, kind and a positive integer version");
    }
    let box=d.get(row,"bounds");
    if !p.bounds(vector(box,"min"),vector(box,"max")) {return fail(string_concat("Invalid asset bounds: ",id));}
    let tags=fallback(d.get(row,"tags"),j.array([]));
    let sockets=fallback(d.get(row,"sockets"),j.object([]));
    let required=fallback(d.get(row,"requiredSockets"),j.array([]));
    if !names(tags) || !d.object(sockets) || !names(required) {return fail(string_concat("Invalid asset tags or sockets: ",id));}
    let error=socketError(sockets,required);
    if error!="" {return fail(error);}
    let rows=values(row,"variants").map(fn(v)=>weighted(v));
    if length(rows)==0 {return fail(string_concat("Asset family needs variants: ",id));}
    let keys=ids(rows);
    let issue=p.variants(rows.map(fn(v)=>variant(v,keys)));
    if issue.code==1 {return fail(string_concat("Invalid or duplicate asset variant in ",id));}
    if issue.code==2 {return fail(string_concat("Invalid variant weight: ",keys.at_or(issue.index,"")));}
    if issue.code==3 {return fail("Asset family needs a positive variant weight");}
    return ok(d.overlay(row,[d.member("tags",tags),d.member("sockets",sockets),d.member("requiredSockets",required),d.member("variants",j.array(rows))]));
}
fn compatible(left:j.Json,right:j.Json)->Bool {
    let kind=d.get(left,"kind");
    let x=fallback(d.get(left,"compatibility"),kind);
    let y=fallback(d.get(right,"compatibility"),kind);
    return p.compatible(left!=j.null() && kind==d.get(right,"kind"),x==y && !d.object(x) && !a.array(x),
        strings(d.get(left,"requiredSockets")),props.keys(d.get(right,"sockets")));
}
