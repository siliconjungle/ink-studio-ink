module StudioAuthorSelection;
import "portauthor_groups.ink" as g;
import "portauthor_document.ink" as d;
import "portauthor_records.ink" as r;
import "std:json" as j;

record Selection {members:List<String>,roots:List<String>,closure:List<String>,error:String,}
record Bookmark {id:String,name:String,members:List<String>,active:List<String>,}
record Removal {doc:d.Editor,removed:List<String>,}
fn entity(rows:List<j.Member>,row:j.Member)->g.Entity {
    let link=d.links(rows,row.value);
    return g.Entity{parent:link.parent,anchor:link.anchor,owner:link.owner};
}
fn names(rows:List<j.Member>,indices:List<u32>)->List<String> {
    return indices.map(fn(i)=>rows.at_or(i,d.member("",j.null())).key);
}
pub fn select(source:j.Json,ids:List<String>)->Selection {
    let rows=d.fields(d.get(source,"entities"));
    let bad=Selection{members:[],roots:[],closure:[],error:"Groups need existing entity IDs"};
    if length(ids)>1024 {return bad;}
    let indices=ids.map(fn(id)=>d.index(rows,id));
    if length(indices.filter(fn(i)=>i==length(rows)))!=0 {return bad;}
    let group=g.select(rows.map(fn(row)=>entity(rows,row)),indices);
    if group.cycle {return Selection{..bad,error:"Cyclic group transform ancestry"};}
    return Selection{members:names(rows,group.members),roots:names(rows,group.roots),closure:names(rows,group.closure),error:""};
}

// JavaScript checks length before trimming and counts UTF-16 code units.
record Bounds {first:u32,end:u32,units:u32,}
fn whitespace(c:u32)->Bool {
    return (c>=9 && c<=13) || c==32 || c==160 || c==5760 || (c>=8192 && c<=8202) ||
        c==8232 || c==8233 || c==8239 || c==8287 || c==12288 || c==65279;
}
fn scan(text:String,i:u32,b:Bounds)->Bounds {
    let c=r.byteAt(text,i);
    if c>=128 && c<192 {return b;}
    let size:u32=if c<128 {1} else {if c<224 {2} else {if c<240 {3} else {4}}};
    let units=b.units+if size==4 {2} else {1};
    let code=if size==1 {c} else {if size==2 {(c-192)*64+r.tail(text,i+1)} else {(c-224)*4096+r.tail(text,i+1)*64+r.tail(text,i+2)}};
    if size<4 && whitespace(code) {return Bounds{..b,units:units};}
    return Bounds{first:if b.end==0 {i} else {b.first},end:i+size,units:units};
}
fn bounds(text:String)->Bounds {
    let start=Bounds{first:0,end:0,units:0};
    return repeat_until(string_byte_len(text),start,fn(b)=>b.units>120,fn(i)=>fn(b)=>scan(text,i,b));
}
fn key(id:String)->Bool {return g.bookmarkKey(id,bounds(id).units);}
fn strings(values:List<j.Json>)->List<String> {
    var out:List<String>=[];
    for item in values {
        let s=j.as_text(item).fold(fn(v)=>v,fn(e)=>"");
        if item==j.text(s) && length(out.filter(fn(v)=>v==s))==0 {out=out.concat([s]);}
    }
    return out;
}
pub fn bookmarks(source:j.Json)->List<Bookmark> {
    let entries=d.get(d.get(d.get(source,"environment"),"presentation"),"groups");
    let rows=j.elements(entries).fold(fn(v)=>v,fn(e)=>[]);
    let entities=d.get(source,"entities");
    var result:Buffer<Bookmark>=Buffer.empty();
    for row in rows {
        let id=d.text(row,"id");
        let name=d.text(row,"name");
        let raw=d.get(row,"members");
        if key(id) && d.get(row,"name")==j.text(name) && j.elements(raw).fold(fn(v)=>true,fn(e)=>false) {
            let members=strings(j.elements(raw).fold(fn(v)=>v,fn(e)=>[]));
            result=result.push(Bookmark{id:id,name:name,members:members,active:members.filter(fn(v)=>d.has(entities,v))});
        }
    }
    return result.freeze();
}
fn serialize(b:Bookmark)->j.Json {
    return j.object([d.member("id",j.text(b.id)),d.member("name",j.text(b.name)),d.member("members",j.array(b.members.map(fn(id)=>j.text(id))))]);
}
fn store(s:d.Editor,rows:List<Bookmark>,label:String)->d.Editor {
    let env=d.get(s.current,"environment");
    let presentation=d.overlay(d.get(env,"presentation"),[d.member("groups",j.array(rows.map(fn(b)=>serialize(b))))]);
    let next=d.overlay(env,[d.member("presentation",presentation)]);
    let draft=if s.label=="" {d.begin(s,label)} else {s};
    let changed=d.stage(draft,d.Patch{metadata:[d.member("environment",next)],upserts:[],removed:[]});
    return if s.label=="" {d.commit(changed)} else {changed};
}
pub fn remember(s:d.Editor,ids:List<String>,id:String,name:Option<String>)->d.Editor {
    let selected=select(s.current,ids);
    if selected.error!="" {return d.Editor{..s,error:selected.error};}
    let raw=name.fold(fn(text)=>text,fn(unit)=>id);
    let b=bounds(raw);
    if !key(id) || !g.bookmarkName(b.units,b.end-b.first,length(selected.members)) {
        return d.Editor{..s,error:"A group bookmark needs an ID, name and selection"};
    }
    let current=bookmarks(s.current);
    if g.replace(current.map(fn(row)=>row.id),id).full {return d.Editor{..s,error:"This document already contains 128 group bookmarks"};}
    let title=string_slice(raw,b.first,b.end).fold(fn(text)=>text,fn(unit)=>"");
    let entry=Bookmark{id:id,name:title,members:selected.members,active:selected.members};
    return store(s,current.filter(fn(row)=>row.id!=id).concat([entry]),"Bookmark group");
}
pub fn forget(s:d.Editor,id:String)->d.Editor {
    let current=bookmarks(s.current);
    let next=current.filter(fn(row)=>row.id!=id);
    if length(next)==length(current) {return s;}
    return store(s,next,"Remove group bookmark");
}
fn erased(source:j.Json,id:String)->List<String> {
    let rows=d.fields(d.get(source,"entities"));
    let links=rows.map(fn(row)=>d.links(rows,row.value));
    return names(rows,r.cascade(links,[d.index(rows,id)]));
}
pub fn remove(s:d.Editor,ids:List<String>,label:Option<String>)->Removal {
    let selection=select(s.current,ids);
    if selection.error!="" {return Removal{doc:d.Editor{..s,error:selection.error},removed:[]};}
    let title=label.fold(fn(text)=>text,fn(unit)=>"Remove group");
    var draft:d.Editor=if s.label=="" {d.begin(s,title)} else {s};
    var removed:List<String>=[];
    for id in selection.members {
        if d.has(d.get(draft.current,"entities"),id) {
            removed=removed.concat(erased(draft.current,id));
            draft=d.remove(draft,id);
        }
    }
    let result=if s.label=="" {d.commit(draft)} else {draft};
    return Removal{doc:result,removed:if result.error=="" {removed} else {[]}};
}

// Clone the closure in paint order. Reserve free IDs before rewriting any
// links so an anchor can point forward and a parent outside the group stays put.
record Copy {doc:d.Editor,ids:j.Json,members:List<String>,}
record Allocation {doc:d.Editor,ids:j.Json,error:String,}
fn mapped(ids:j.Json,id:String)->String {
    return if d.has(ids,id) {d.text(ids,id)} else {id};
}
fn reserve(draft:d.Editor,rows:List<j.Member>)->Allocation {
    var next:d.Editor=draft;
    var ids:j.Json=j.object([]);
    for row in rows {
        if !d.object(d.get(row.value,"derived")) && next.error=="" {
            let made=d.create(next,d.text(row.value,"type"),[d.member("seed",d.get(row.value,"seed"))]);
            let all=d.fields(d.get(made.current,"entities"));
            if made.error=="" {
                let id=all.at_or(length(all)-1,row).key;
                ids=d.overlay(ids,[d.member(row.key,j.text(id))]);
            }
            next=made;
        }
    }
    return Allocation{doc:next,ids:ids,error:next.error};
}
fn deriveNames(rows:List<j.Member>,ids:j.Json)->j.Json {
    var result:j.Json=ids;
    for row in rows {
        let generated=d.get(row.value,"derived");
        let owner=d.text(generated,"owner");
        if !d.has(result,row.key) && d.has(result,owner) {
            let target=r.derived(d.text(result,owner),d.text(generated,"rule"),d.text(generated,"key"));
            result=d.overlay(result,[d.member(row.key,j.text(target))]);
        }
    }
    return result;
}
fn remapLinks(row:j.Json,ids:j.Json)->j.Json {
    let parent=d.text(row,"parent");
    let anchor=d.get(row,"anchor");
    let host=d.text(anchor,"host");
    let next=if parent=="" {row} else {d.overlay(row,[d.member("parent",j.text(mapped(ids,parent)))])};
    if host=="" {return next;}
    let placement=d.overlay(anchor,[d.member("host",j.text(mapped(ids,host)))]);
    return d.overlay(next,[d.member("anchor",placement)]);
}
fn cloneRow(row:j.Member,ids:j.Json)->j.Member {
    let name=d.text(ids,row.key);
    let links=remapLinks(row.value,ids);
    let overrides=remapLinks(d.get(row.value,"overrides"),ids);
    let out=d.overlay(links,[d.member("id",j.text(name)),d.member("overrides",overrides)]);
    let detail=d.get(out,"derived");
    if !d.object(detail) {return d.member(name,out);}
    let owner=d.text(ids,d.text(detail,"owner"));
    let generated=d.overlay(detail,[d.member("owner",j.text(owner))]);
    return d.member(name,d.overlay(out,[d.member("derived",generated)]));
}
fn rejected(doc:d.Editor,error:String)->Copy {return Copy{doc:d.Editor{..doc,error:error},ids:j.object([]),members:[]};}
pub fn copy(doc:d.Editor,ids:List<String>,label:Option<String>)->Copy {
    let selected=select(doc.current,ids);
    if selected.error!="" {return rejected(doc,selected.error);}
    if length(selected.members)==0 {return Copy{doc:doc,ids:j.object([]),members:[]};}
    let source=d.fields(d.get(doc.current,"entities"));
    let rows=source.filter(fn(row)=>length(selected.closure.filter(fn(id)=>id==row.key))>0);
    let title=label.fold(fn(v)=>v,fn(unit)=>"Duplicate group");
    let draft=if doc.label=="" {d.begin(doc,title)} else {doc};
    let allocated=reserve(draft,rows);
    if allocated.error!="" {return rejected(doc,allocated.error);}
    let names=repeat_until(length(rows),allocated.ids,fn(table)=>length(d.fields(table))==length(rows),fn(i)=>fn(table)=>deriveNames(rows,table));
    if length(d.fields(names))!=length(rows) {return rejected(doc,"Include the owner to duplicate generated details");}
    let writes=rows.map(fn(row)=>cloneRow(row,names));
    let edited=d.stage(allocated.doc,d.Patch{metadata:[],upserts:writes,removed:[]});
    let result=if doc.label=="" {d.commit(edited)} else {edited};
    if result.error!="" {return rejected(doc,result.error);}
    return Copy{doc:result,ids:names,members:selected.members.map(fn(id)=>mapped(names,id))};
}
