module StudioAuthorDocument;
import "portauthor_json.ink" as safe;
import "std:json" as j;
import "std:binary64_decimal" as decimal;
import "portauthor_records.ink" as r;

// Retained editor views use ordered JSON members. A patch is a shallow
// replacement of complete records, unlike a parameter merge in doc.update.
record Patch {metadata:List<j.Member>,upserts:List<j.Member>,removed:List<String>,}
record View {snapshot:j.Json,error:String,}
fn member(key:String,value:j.Json)->j.Member {return j.Member{key:key,value:value};}
fn fields(value:j.Json)->List<j.Member> {return j.members(value).fold(fn(rows)=>rows,fn(e)=>[]);}
fn object(value:j.Json)->Bool {return j.members(value).fold(fn(rows)=>true,fn(e)=>false);}
fn get(value:j.Json,key:String)->j.Json {return j.lookup(fields(value),key).fold(fn(v)=>v,fn(unit)=>j.null());}
fn has(value:j.Json,key:String)->Bool {return j.lookup(fields(value),key).fold(fn(v)=>true,fn(unit)=>false);}
fn text(value:j.Json,key:String)->String {return j.as_text(get(value,key)).fold(fn(s)=>s,fn(e)=>"");}
fn number(value:j.Json)->f64 {
    let bad=f64_from_bits(9221120237041090560);
    return j.as_number(value).fold(fn(token)=>f64_from_decimal(token).fold(fn(n)=>n,fn(unit)=>bad),fn(e)=>bad);
}
fn index(rows:List<j.Member>,id:String)->u32 {
    var at:u32=0;
    var found:u32=length(rows);
    for row in rows {
        if row.key==id {found=at;}
        at=at+1;
    }
    return found;
}
fn links(rows:List<j.Member>,entity:j.Json)->r.Links {
    return r.Links{parent:index(rows,text(entity,"parent")),anchor:index(rows,text(get(entity,"anchor"),"host")),
        owner:index(rows,text(get(entity,"derived"),"owner"))};
}
fn display(row:j.Json,key:String)->String {
    if !has(row,key) {return "undefined";}
    let v=get(row,key);
    if v==j.null() {return "null";}
    if v==j.boolean(false) {return "false";}
    if v==j.boolean(true) {return "true";}
    if is_finite(number(v)) {return token(number(v));}
    return j.as_text(v).fold(fn(t)=>t,fn(e)=>"[object Object]");
}
fn issue(row:j.Member,edge:r.Links,count:u32,styles:j.Json)->String {
    let e=row.value;
    let a=get(e,"anchor");
    let uv=j.elements(get(a,"uv")).fold(fn(items)=>items,fn(err)=>[]);
    let d=get(e,"derived");
    let owner=text(d,"owner");
    let rule=text(d,"rule");
    let key=text(d,"key");
    let plain=d==j.null() || d==j.boolean(false) || d==j.text("") || number(d)==0f64;
    let style=text(e,"styleRef");
    let check=r.entity(r.Entity{key:row.key,same:text(e,"id")==row.key,kind:text(e,"type"),seed:number(get(e,"seed")),
        maps:object(get(e,"parameters")) && object(get(e,"overrides")),
        parent:has(e,"parent") && (get(e,"parent")==j.null() || (edge.parent<count && text(e,"parent")!=row.key)),
        style:has(e,"styleRef") && (get(e,"styleRef")==j.null() || has(styles,style)),
        host:has(e,"anchor") && (a==j.null() || (edge.anchor<count && text(a,"host")!=row.key)),
        surface:a==j.null() || r.named(text(a,"surface")),
        uv:a==j.null() || (length(uv)==2 && length(uv.filter(fn(v)=>is_finite(number(v))))==2),
        owner:plain || (edge.owner<count && owner!=row.key && r.named(rule) && r.named(key)),
        stable:plain || row.key==r.derived(owner,rule,key)});
    if check==0 {return "";}
    if check==4 {return string_concat("Missing style ",string_concat(display(e,"styleRef"),string_concat(" on ",row.key)));}
    let names=["","Invalid entity: ","Entity parameters and overrides must be objects: ","Missing or self parent: ","",
        "Missing or self anchor host: ","Anchor needs a named surface: ","Anchor needs finite uv: ",
        "Invalid generated ownership: ","Unstable generated identity: "];
    return string_concat(names.at_or(check,""),row.key);
}
pub fn validate(spec:j.Json)->String {
    let invalid=safe.check(spec);
    if invalid!="" {return invalid;}
    return structural(spec);
}
fn structural(spec:j.Json)->String {
    if text(spec,"format")!="ink-studio/authoring" {return "Not an ink-studio authoring document";}
    if number(get(spec,"version"))!=1f64 {return string_concat("Unsupported authoring document version: ",display(spec,"version"));}
    if !r.identity(text(spec,"id"),number(get(spec,"seed")),number(get(spec,"nextId"))) {return "Invalid document identity, seed or nextId";}
    let entities=get(spec,"entities");
    let styles=get(spec,"styles");
    if !object(entities) || !object(styles) || !object(get(spec,"environment")) {return "Document maps are required";}
    var error:String="";
    for row in fields(styles) {
        if error=="" && (!r.named(row.key) || !object(row.value)) {error=string_concat("Invalid style: ",row.key);}
    }
    let rows=fields(entities);
    var edges:Buffer<List<u32>>=Buffer.empty();
    for row in rows {
        let edge=links(rows,row.value);
        if error=="" {error=issue(row,edge,length(rows),styles);}
        edges=edges.push([edge.parent,edge.anchor,edge.owner]);
    }
    if error!="" {return error;}
    let cycle=r.dependencies(edges.freeze()).cycle;
    if length(cycle)==0 {return "";}
    let id=cycle.at_or(length(cycle)-1,0);
    return string_concat("Cyclic parent, anchor or ownership at ",rows.at_or(id,member("",j.null())).key);
}
pub fn validateData(spec:j.Json)->Result<j.Json,String> {
    let problem=validate(spec);
    if problem!="" {return Err(problem);}
    return Ok(spec);
}
pub fn documentView(spec:j.Json)->View {
    let problem=validate(spec);
    return View{snapshot:if problem=="" {spec} else {j.null()},error:problem};
}
fn overlay(before:j.Json,incoming:List<j.Member>)->j.Json {
    let existing=fields(before).map(fn(row)=>member(row.key,j.lookup(incoming,row.key).fold(fn(v)=>v,fn(unit)=>row.value)));
    return j.object(existing.concat(incoming.filter(fn(row)=>!has(before,row.key))));
}
fn apply(spec:j.Json,patch:Patch)->j.Json {
    let merged=overlay(get(spec,"entities"),patch.upserts);
    let kept=fields(merged).filter(fn(row)=>length(patch.removed.filter(fn(id)=>id==row.key))==0);
    return overlay(spec,patch.metadata.concat([member("entities",j.object(kept))]));
}
fn legal(patch:Patch)->Bool {
    return r.validPatch(true,true,has(j.object(patch.metadata),"entities"),true,patch.removed);
}
pub fn patchDocumentView(source:View,patch:Patch)->View {
    if !legal(patch) {return View{snapshot:j.null(),error:"Invalid document view patch"};}
    if source.error!="" {return source;}
    let rows=safe.check(j.object(patch.upserts));
    if rows!="" {return View{snapshot:j.null(),error:rows};}
    let metadata=safe.check(j.object(patch.metadata));
    if metadata!="" {return View{snapshot:j.null(),error:metadata};}
    let snapshot=apply(source.snapshot,patch);
    let issue=structural(snapshot);
    return View{snapshot:if issue=="" {snapshot} else {j.null()},error:issue};
}

// Decode the patch envelope before coercing arrays or records. A malformed
// payload must never become an empty patch on the retained document.
pub fn patchView(source:j.Json,changes:j.Json)->View {
    let metadata=if has(changes,"metadata") {get(changes,"metadata")} else {j.object([])};
    let upserts=if has(changes,"upserts") {get(changes,"upserts")} else {j.object([])};
    let removed=if has(changes,"removed") {get(changes,"removed")} else {j.array([])};
    let array=j.elements(removed).fold(fn(items)=>true,fn(e)=>false);
    let items=j.elements(removed).fold(fn(rows)=>rows,fn(e)=>[]);
    let ids=items.map(fn(v)=>j.as_text(v).fold(fn(id)=>id,fn(e)=>""));
    if !r.validPatch(object(metadata),object(upserts),has(metadata,"entities"),array,ids) {
        return View{snapshot:j.null(),error:"Invalid document view patch"};
    }
    let patch=Patch{metadata:fields(metadata),upserts:fields(upserts),removed:ids};
    return patchDocumentView(documentView(source),patch);
}

// Stack entries hold the snapshot to restore, as in exportSession. A
// transaction may temporarily leave dangling links while a room is rebuilt.
record Entry {label:String,snapshot:j.Json,}
record Editor {current:j.Json,base:j.Json,label:String,limit:u32,revision:f64,
    past:List<Entry>,future:List<Entry>,error:String,}
pub fn document(source:View,limit:u32)->Editor {
    return Editor{current:source.snapshot,base:j.null(),label:"",limit:limit,revision:0f64,past:[],future:[],error:source.error};
}
pub fn empty(limit:u32)->Editor {
    return document(documentView(j.object([member("format",j.text("ink-studio/authoring")),member("version",j.number("1")),
        member("id",j.text("world")),member("seed",j.number("1")),member("nextId",j.number("1")),
        member("entities",j.object([])),member("styles",j.object([])),member("environment",j.object([]))])),limit);
}
pub fn begin(s:Editor,label:String)->Editor {
    if s.label!="" {return Editor{..s,error:"A document transaction is already active"};}
    return Editor{..s,label:if label=="" {"Edit"} else {label},base:s.current,error:""};
}
pub fn stage(s:Editor,patch:Patch)->Editor {
    if s.label=="" {return Editor{..s,error:"No active transaction"};}
    if !legal(patch) {return Editor{..s,error:"Invalid document view patch"};}
    return Editor{..s,current:apply(s.current,patch),error:""};
}
pub fn cancel(s:Editor)->Editor {
    if s.label=="" {return s;}
    return Editor{..s,current:s.base,base:j.null(),label:"",error:""};
}
pub fn commit(s:Editor)->Editor {
    if s.label=="" {return Editor{..s,error:"No active transaction"};}
    let problem=validate(s.current);
    if problem!="" {return Editor{..cancel(s),error:problem};}
    let plan=r.commit(s.current==s.base,f64_from_u32(s.limit),f64_from_u32(length(s.past)),s.revision);
    if !plan.changed {return cancel(s);}
    let past=if plan.discard {s.past.drop(1)} else {s.past};
    let saved=if plan.save {past.concat([Entry{label:s.label,snapshot:s.base}])} else {past};
    return Editor{..s,past:saved,future:[],base:j.null(),label:"",revision:plan.revision,error:""};
}
fn travel(s:Editor,back:Bool)->Editor {
    let stack=if back {s.past} else {s.future};
    let action=r.travel(s.label!="",length(stack)>0);
    if action==0 {return Editor{..s,error:string_concat("Finish the active transaction before ",if back {"undo"} else {"redo"})};}
    if action==1 {return Editor{..s,error:""};}
    let n=length(stack)-1;
    let next=stack.at_or(n,Entry{label:"",snapshot:j.null()});
    let pushed=Entry{label:next.label,snapshot:s.current};
    return Editor{..s,current:next.snapshot,revision:s.revision+1f64,error:"",
        past:if back {stack.take(n)} else {s.past.concat([pushed])},
        future:if back {s.future.concat([pushed])} else {stack.take(n)}};
}
pub fn undo(s:Editor)->Editor {return travel(s,true);}
pub fn redo(s:Editor)->Editor {return travel(s,false);}
// The suppression map is keyed by JSON.stringify([rule,key]), not
// the URI path. Preserve Unicode, escaping only JSON string delimiters
// and controls. Continuation bytes are consumed with their lead byte.
fn quotedByte(text:String,i:u32)->String {
    let c=r.byteAt(text,i);
    if c==34 {return "\\\"";}
    if c==92 {return "\\\\";}
    if c>=8 && c<=13 && c!=11 {return ["\\b","\\t","\\n","","\\f","\\r"].at_or(c-8,"");}
    if c<32 {
        let low=rem_or(c,16,0);
        let hex=string_slice("0123456789abcdef",low,low+1).fold(fn(s)=>s,fn(unit)=>"");
        return string_concat(if c<16 {"\\u000"} else {"\\u001"},hex);
    }
    if c>=128 && c<192 {return "";}
    let size:u32=if c<128 {1} else {if c<224 {2} else {if c<240 {3} else {4}}};
    return string_slice(text,i,i+size).fold(fn(s)=>s,fn(unit)=>"");
}
fn quoted(text:String)->String {
    return repeat_until(string_byte_len(text),"",fn(s)=>false,fn(i)=>fn(s)=>string_concat(s,quotedByte(text,i)));
}
fn slot(rule:String,key:String)->String {
    return string_concat("[\"",string_concat(quoted(rule),string_concat("\",\"",string_concat(quoted(key),"\"]"))));
}
fn suppression(entities:j.Json,owner:String,name:String,erase:Bool)->List<j.Member> {
    let row=get(entities,owner);
    let prior=get(row,"overrides");
    let blocked=get(prior,"suppressed");
    if erase && !has(blocked,name) {return [];}
    let updated=if erase {j.object(fields(blocked).filter(fn(item)=>item.key!=name))} else {overlay(blocked,[member(name,j.boolean(true))])};
    let overrides=overlay(prior,[member("suppressed",updated)]);
    return [member(owner,overlay(row,[member("overrides",overrides)]))];
}
pub fn allow(s:Editor,owner:String,rule:String,key:String)->Editor {
    let entities=get(s.current,"entities");
    if !has(entities,owner) {return Editor{..s,error:string_concat("Unknown entity: ",owner)};}
    let id=r.derived(owner,rule,key);
    if has(entities,id) && !object(get(get(entities,id),"derived")) {return Editor{..s,error:"The slot is occupied by promoted detail"};}
    let rows=suppression(entities,owner,slot(rule,key),true);
    let draft=if s.label=="" {begin(s,"Restore generated slot")} else {s};
    let result=stage(draft,Patch{metadata:[],upserts:rows,removed:[]});
    return if s.label=="" {commit(result)} else {result};
}
pub fn remove(s:Editor,id:String)->Editor {
    let rows=fields(get(s.current,"entities"));
    let root=index(rows,id);
    if root==length(rows) {return Editor{..s,error:string_concat("Unknown entity: ",id)};}
    let dropped=r.cascade(rows.map(fn(row)=>links(rows,row.value)),[root]);
    let ids=dropped.map(fn(i)=>rows.at_or(i,member("",j.null())).key);
    let draft=if s.label=="" {begin(s,string_concat("Remove ",id))} else {s};
    let entities=get(s.current,"entities");
    let generated=get(get(entities,id),"derived");
    let name=slot(text(generated,"rule"),text(generated,"key"));
    let changes=if object(generated) {suppression(entities,text(generated,"owner"),name,false)} else {[]};
    let result=stage(draft,Patch{metadata:[],upserts:changes,removed:ids});
    return if s.label=="" {commit(result)} else {result};
}

record Allocation {id:String,next:f64,}
fn token(value:f64)->String {return decimal.finite(value).fold(fn(s)=>s,fn(unit)=>"");}
fn candidate(rows:j.Json,id:String,next:f64)->Allocation {
    return Allocation{id:if has(rows,id) {""} else {id},next:next+1f64};
}
fn allocate(kind:String,rows:j.Json,start:f64)->Allocation {
    let prefix=string_concat(kind,"-");
    let first=Allocation{id:"",next:start};
    return repeat_until(length(fields(rows))+1,first,fn(a)=>a.id!="",fn(i)=>fn(a)=>
        candidate(rows,string_concat(prefix,token(a.next)),a.next));
}
fn buildRecord(spec:j.Json,kind:String,id:String,options:List<j.Member>)->j.Json {
    let seed=r.hashText(id,Some(number(get(spec,"seed"))));
    let base=j.object([member("id",j.text(id)),member("type",j.text(kind)),member("seed",j.number(token(seed))),
        member("parent",j.null()),member("styleRef",j.null()),member("anchor",j.null()),member("parameters",j.object([])),member("overrides",j.object([]))]);
    return overlay(base,options.filter(fn(pair)=>pair.key!="type" && pair.key!="id"));
}
pub fn create(s:Editor,kind:String,options:List<j.Member>)->Editor {
    let data=j.object(options);
    let entities=get(s.current,"entities");
    let next=number(get(s.current,"nextId"));
    let choice=if has(data,"id") {Allocation{id:text(data,"id"),next:next}} else {allocate(kind,entities,next)};
    let id=choice.id;
    if !r.named(id) || has(entities,id) {return Editor{..s,error:string_concat("Duplicate or invalid entity id: ",id)};}
    if get(data,"derived")!=j.null() {return Editor{..s,error:"Use derive() for generated entities"};}
    if !r.named(kind) {return Editor{..s,error:"Entity type must be a non-empty string"};}
    let row=buildRecord(s.current,kind,id,options);
    let patch=Patch{metadata:[member("nextId",j.number(token(choice.next)))],upserts:[member(id,row)],removed:[]};
    let draft=if s.label=="" {begin(s,string_concat("Create ",kind))} else {s};
    let result=stage(draft,patch);
    return if s.label=="" {commit(result)} else {result};
}

// The original persists one adjacent snapshot per stack entry. Restoring a
// draft must keep its pre-edit base separate from the visible working copy.
record Session {format:String,version:f64,historyLimit:u32,revision:f64,current:j.Json,
    undo:List<Entry>,redo:List<Entry>,draft:Option<Entry>,}
pub fn exportSession(s:Editor)->Session {
    let editing=s.label!="";
    return Session{format:"ink-studio/authoring-session",version:1f64,historyLimit:s.limit,revision:s.revision,
        current:if editing {s.base} else {s.current},undo:s.past,redo:s.future,
        draft:if editing {Some(Entry{label:s.label,snapshot:s.current})} else {None}};
}
pub fn restoreSession(s:Editor,saved:Session)->Editor {
    if s.label!="" {return Editor{..s,error:"Finish or close the active authoring session first"};}
    if !r.session(saved.format,saved.version,f64_from_u32(s.limit),f64_from_u32(saved.historyLimit),saved.revision,
        f64_from_u32(length(saved.undo)),f64_from_u32(length(saved.redo))) {
        return Editor{..s,error:"Invalid authoring session or incompatible history limit"};
    }
    let pending=saved.draft.fold(fn(row)=>[row],fn(unit)=>[]);
    var error:String=validate(saved.current);
    for row in saved.undo.concat(saved.redo).concat(pending) {
        if error=="" {error=if row.label=="" {"Invalid authoring session entry"} else {validate(row.snapshot)};}
    }
    if error!="" {return Editor{..s,error:error};}
    let active=Editor{..s,current:saved.current,revision:saved.revision,past:saved.undo,future:saved.redo,error:""};
    return saved.draft.fold(fn(row)=>Editor{..active,current:row.snapshot,base:saved.current,label:row.label},fn(unit)=>active);
}
