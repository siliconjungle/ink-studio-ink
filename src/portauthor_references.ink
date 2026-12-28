module StudioAuthorReferences;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_selection.ink" as trim;
import "portauthor_records.ink" as r;
import "portauthor_paths.ink" as p;
import "portauthor_tables.ink" as tables;

fn only(value:j.Json,keys:List<String>)->Bool {
    return d.object(value) && length(d.fields(value).filter(fn(row)=>length(keys.filter(fn(k)=>k==row.key))==0))==0;
}
fn items(value:j.Json)->List<j.Json> {return j.elements(value).fold(fn(v)=>v,fn(e)=>[]);}
fn array(value:j.Json)->Bool {return j.elements(value).fold(fn(v)=>true,fn(e)=>false);}
fn string(value:j.Json)->Bool {return j.as_text(value).fold(fn(v)=>true,fn(e)=>false);}
fn bytes(text:String)->List<u32> {
    let start:Buffer<u32>=Buffer.empty();
    let data=repeat_until(string_byte_len(text),start,fn(b)=>false,fn(i)=>fn(b)=>b.push(r.byteAt(text,i)));
    return data.freeze();
}
fn ref(row:j.Json)->p.Ref {
    let id=d.text(row,"asset");
    let sha=d.text(row,"sha256");
    return p.Ref{asset:if string_byte_len(id)<=160 {bytes(id)} else {[]},revision:d.number(d.get(row,"revision")),
        missing:!d.has(row,"sha256"),sha:if string_byte_len(sha)==64 {bytes(sha)} else {[]}};
}
pub fn key(row:j.Json)->String {return p.key(d.text(row,"asset"),d.token(d.number(d.get(row,"revision"))));}
pub fn isRef(row:j.Json)->Bool {
    return p.isRef(d.has(row,"asset"),string(d.get(row,"asset")),j.as_number(d.get(row,"revision")).fold(fn(n)=>true,fn(e)=>false));
}
pub fn validRef(row:j.Json)->Bool {return only(row,["asset","revision","sha256"]) && p.validRef(ref(row));}
pub fn validSlots(value:j.Json)->Bool {
    let slots=d.fields(value);
    return d.object(value) && p.slots(slots.map(fn(row)=>row.key)) && length(slots.filter(fn(row)=>!validRef(row.value)))==0;
}
// As in the source, this is a filename syntax check, not a sandbox.
pub fn localFile(text:String)->Bool {
    let n=string_byte_len(text);
    if n==0 || n>12288 || r.byteAt(text,0)==47 {return false;}
    let b=repeat_until(n,trim.Bounds{first:0,end:0,units:0},fn(q)=>q.units>4096,fn(i)=>fn(q)=>trim.scan(text,i,q));
    if b.first!=0 || b.end!=n || b.units>4096 {return false;}
    return p.pathChars(bytes(text).filter(fn(c)=>c<128 || c>=192),true);
}
fn lower(text:String,i:u32)->String {
    let c=r.byteAt(text,i);
    if c>=65 && c<=90 {return string_slice("abcdefghijklmnopqrstuvwxyz",c-65,c-64).fold(fn(v)=>v,fn(unit)=>"");}
    return string_slice(text,i,i+1).fold(fn(v)=>v,fn(unit)=>"#");
}
fn suffix(text:String)->String {
    let n=string_byte_len(text);
    let start=if n>11 {n-11} else {0};
    return repeat_until(n-start,"",fn(s)=>false,fn(i)=>fn(s)=>string_concat(s,lower(text,start+i)));
}
record Registry {entries:List<j.Json>,error:String,}
fn slot(names:List<String>,name:String)->u32 {
    return repeat_until(length(names),0,fn(i)=>names.at_or(i,"")==name,fn(i)=>fn(v)=>v+1);
}
pub fn compile(document:j.Json,draft:Bool)->Registry {
    let raw=d.get(document,"entries");
    let rows=items(raw);
    if !only(document,["format","version","entries"]) || d.text(document,"format")!="ink-studio/asset-registry" ||
        d.number(d.get(document,"version"))!=1f64 || !array(raw) || length(rows)>4096 {
        return Registry{entries:[],error:"Expected a version 1 Ink asset registry"};
    }
    let assets=rows.map(fn(row)=>d.text(row,"asset"));
    let keys=rows.map(fn(row)=>key(row));
    var entries:Buffer<p.Entry>=Buffer.empty();
    for row in rows {
        let file=d.text(row,"file");
        let allowed=only(row,["asset","revision","kind","file","sha256"]) && localFile(file);
        entries=entries.push(p.Entry{ref:ref(row),kind:d.text(row,"kind"),file:suffix(file),allowed:allowed,
            asset:slot(assets,d.text(row,"asset")),identity:slot(keys,key(row))});
    }
    let failure=p.compile(entries.freeze(),draft);
    if failure.code==0 {return Registry{entries:rows,error:""};}
    if failure.code==2 {return Registry{entries:[],error:string_concat("Duplicate asset revision ",keys.at_or(failure.index,""))};}
    if failure.code==3 {return Registry{entries:[],error:string_concat("Asset kind changed across revisions of ",assets.at_or(failure.index,""))};}
    return Registry{entries:[],error:"Invalid asset registry entry. Use a namespaced ID, exact revision, typed local file and SHA-256."};
}
pub fn bind(registry:Registry,reference:j.Json,expected:Option<List<String>>)->d.View {
    if registry.error!="" {return d.View{snapshot:j.null(),error:registry.error};}
    if !validRef(reference) {return d.View{snapshot:j.null(),error:"Expected an asset ID with an exact positive revision"};}
    let name=key(reference);
    let row=registry.entries.filter(fn(entry)=>key(entry)==name).at_or(0,j.null());
    let kinds=expected.fold(fn(v)=>v,fn(unit)=>[]);
    let kind=d.text(row,"kind");
    let same=!d.has(reference,"sha256") || d.get(reference,"sha256")==d.get(row,"sha256");
    let code=p.bind(row!=j.null(),kind,expected.fold(fn(v)=>true,fn(unit)=>false),kinds,same);
    if code==1 {return d.View{snapshot:j.null(),error:string_concat("Unknown asset revision ",name)};}
    if code==2 {
        let list=foldl(kinds,"",fn(v)=>fn(s)=>if s=="" {v} else {string_concat(s,string_concat(" or ",v))});
        let reason=string_concat(" has kind ",string_concat(kind,string_concat(". Expected ",string_concat(list,"."))));
        return d.View{snapshot:j.null(),error:string_concat(name,reason)};
    }
    if code==3 {return d.View{snapshot:j.null(),error:string_concat("Asset reference SHA-256 does not match registry for ",name)};}
    return d.View{snapshot:row,error:""};
}
fn at(value:j.Json,path:List<String>)->j.Json {
    return foldl(path,value,fn(k)=>fn(node)=>d.get(node,k));
}
fn put(value:j.Json,path:List<String>,next:j.Json)->j.Json {
    let count=length(path);
    return repeat_until(count,next,fn(node)=>false,fn(i)=>fn(node)=>
        d.overlay(at(value,path.take(count-i-1)),[d.member(path.at_or(count-i-1,""),node)]));
}
record Request {reference:j.Json,kind:String,}
record Comparison {current:j.Json,resolved:j.Json,}
pub fn visual(document:j.Json,category:String,resolve:fn(Request)->j.Json)->j.Json {
    var result:j.Json=document;
    for route in tables.routes(category) {
        let reference=at(document,route.path);
        if isRef(reference) {result=put(result,route.path,resolve(Request{reference:reference,kind:route.kind}));}
    }
    return result;
}
pub fn restoreScene(document:j.Json,authored:j.Json,resolved:j.Json,equal:fn(Comparison)->Bool)->j.Json {
    var result:j.Json=document;
    for route in tables.routes("scene") {
        let reference=at(authored,route.path);
        if isRef(reference) {
            let pair=Comparison{current:at(result,route.path),resolved:at(resolved,route.path)};
            if equal(pair) {result=put(result,route.path,reference);}
        }
    }
    return result;
}
