module StudioAuthorTileRemap;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_references.ink" as a;
import "portauthor_tile_palette.ink" as m;
import "portauthor_tile_sources.ink" as src;
import "portauthor_tile_collections.ink" as c;
import "portauthor_edits.ink" as edits;
import "portauthor_assets.ink" as assets;

fn channel(doc:j.Json)->j.Json {return f.fallback(d.get(d.get(doc,"uvBindings"),"pigment"),j.number("0"));}
fn uv(corner:j.Json,set:j.Json)->j.Json {
    if d.number(set)==0f64 {return d.get(corner,"uv");}
    return d.get(d.get(corner,"attributes"),edits.uvKey(d.token(d.number(set))));
}
fn vertices(face:j.Json)->List<String> {return f.values(face,"corners").map(fn(row)=>d.text(row,"vertex"));}
fn slots(parent:j.Json,face:j.Json,mesh:String,set:j.Json)->j.Json {
    let source=d.get(face,"sourceQuad");
    let corners=f.values(face,"corners");
    if d.text(source,"mesh")!=mesh || d.text(source,"face")!=d.text(parent,"id") || length(corners)!=3 ||
        d.get(face,"material")!=d.get(parent,"material") {return j.null();}
    let keys=f.strings(d.get(source,"corners"));
    let ids=vertices(parent);
    let prior=f.values(parent,"corners");
    var result:List<j.Json>=[];
    for corner in corners {
        let index=a.slot(ids,d.text(corner,"vertex"));
        let old=prior.at_or(index,j.null());
        if index<4 && m.has(keys,d.text(old,"id")) && src.sameMaterial(uv(corner,set),uv(old,set)) {
            result=result.concat([m.integer(index)]);
        }
    }
    return if length(result)==3 {j.array(result)} else {j.null()};
}
fn fresh(ids:List<String>,key:String)->String {
    let base=string_concat("tileset/",key);
    return repeat_until(length(ids),base,fn(v)=>!m.has(ids,v),fn(i)=>fn(v)=>string_concat(base,string_concat("/",d.token(f64_from_u32(i+2)))));
}
fn split(prior:j.Json,row:j.Json,before:j.Json,after:j.Json,used:List<String>)->List<j.Json> {
    let review=d.get(row,"review");
    let ids=f.strings(d.get(review,"candidates"));
    let key=d.text(prior,"element");
    let parent=f.find(f.values(before,"faces"),key);
    if src.truth(prior,"review") || !src.isSourceBinding(prior) || d.text(review,"reason")!="split" ||
        length(f.values(parent,"corners"))!=4 || length(ids)!=2 || !m.has(ids,key) {return [row];}
    let faces=f.values(after,"faces");
    let orders=ids.map(fn(id)=>slots(parent,f.find(faces,id),d.text(before,"id"),channel(before)));
    if length(orders.filter(fn(v)=>v==j.null()))>0 {return [row];}
    return ids.map_indexed(fn(i)=>fn(id)=>d.overlay(prior,[m.text("id",if id==key {d.text(prior,"id")} else {fresh(used,id)}),
        m.text("element",id),d.member("data",m.set(d.get(prior,"data"),"uvCorners",orders.at_or(i,j.null())))]));
}
pub fn splitSources(original:List<j.Json>,remapped:List<j.Json>,before:j.Json,after:j.Json)->List<j.Json> {
    if !src.sameMaterial(channel(before),channel(after)) ||
        length(remapped.filter(fn(row)=>src.isSourceBinding(row) && d.text(d.get(row,"review"),"reason")=="split"))==0 {return remapped;}
    var used:List<String>=f.ids(remapped);
    var result:List<j.Json>=[];
    var i:u32=0;
    for row in remapped {
        let children=split(original.at_or(i,j.null()),row,before,after,used);
        result=result.concat(children);
        if length(children)==2 {used=used.concat(f.ids(children));}
        i=i+1;
    }
    return result;
}
fn reviewed(row:j.Json)->Bool {return src.truth(row,"review") || src.truth(d.get(row,"data"),"review");}
fn payload(row:j.Json)->j.Json {return j.object(d.fields(d.get(row,"data")).filter(fn(field)=>field.key!="uvCorners"));}
fn reorder(source:j.Json,order:List<j.Json>)->j.Json {
    let base=[j.number("0"),j.number("1"),j.number("2"),j.number("3")];
    if order==base {return source;}
    let paint=c.paintOrientation(f.fallback(d.get(source,"paint"),j.object([])));
    if paint.error!="" {return j.null();}
    let prior=src.paintCorners(base,paint.snapshot);
    let wanted=order.map(fn(slot)=>prior.at_or(assets.word(d.number(slot)),j.null()));
    let turns:List<u32>=[0,90,180,270];
    let choices=turns.map(fn(turn)=>m.set(paint.snapshot,"rotation",m.integer(turn))).filter(fn(p)=>src.paintCorners(base,p)==wanted);
    return if length(choices)==0 {j.null()} else {m.set(source,"paint",choices.at_or(0,j.null()))};
}
fn slotMap(rows:List<j.Json>,faces:List<j.Json>,quad:j.Json,set:j.Json)->j.Json {
    let ids=vertices(quad);
    var assigned:j.Json=j.object([]);
    var valid:Bool=true;
    for row in rows {
        let face=f.find(faces,d.text(row,"element"));
        let order=src.sourceCorners(row,3).fold(fn(v)=>v,fn(unit)=>[]);
        if length(order)!=3 || d.get(face,"material")!=d.get(quad,"material") {valid=false;}
        var i:u32=0;
        for corner in f.values(face,"corners") {
            let id=d.text(corner,"vertex");
            let target=f.values(quad,"corners").at_or(a.slot(ids,id),j.null());
            let index=m.integer(order.at_or(i,4));
            if target==j.null() || !src.sameMaterial(uv(target,set),uv(corner,set)) || m.defaults(assigned,id,index)!=index {valid=false;}
            assigned=m.set(assigned,id,index);
            i=i+1;
        }
    }
    let map=assigned;
    if !valid || length(ids.filter(fn(id)=>!d.has(map,id)))>0 {return j.null();}
    return map;
}
fn matching(rows:List<j.Json>,faces:List<j.Json>,quad:j.Json,set:j.Json)->j.Json {
    let first=rows.at_or(0,j.null());
    let second=rows.at_or(1,j.null());
    if length(rows)!=2 || d.text(first,"element")==d.text(second,"element") || reviewed(first) || reviewed(second) ||
        !src.sameMaterial(payload(first),payload(second)) {return j.null();}
    let map=slotMap(rows,faces,quad,set);
    if map==j.null() {return j.null();}
    let ids=vertices(quad);
    return reorder(payload(first),ids.map(fn(id)=>d.get(map,id)));
}
fn onFace(rows:List<j.Json>,id:String)->List<j.Json> {return rows.filter(fn(row)=>d.text(row,"element")==id);}
fn changesFor(group:j.Json,rows:List<j.Json>,before:j.Json,after:j.Json)->List<j.Member> {
    let from=f.strings(d.get(group,"from"));
    let to=f.strings(d.get(group,"to"));
    if d.text(group,"status")!="merged" || length(from)!=2 || length(to)!=1 {return [];}
    let id=to.at_or(0,"");
    let quad=f.find(f.values(after,"faces"),id);
    let faces=f.values(before,"faces");
    let candidates=onFace(rows,from.at_or(0,"")).concat(onFace(rows,from.at_or(1,"")));
    if length(candidates)==0 || length(vertices(quad))!=4 || length(from.filter(fn(key)=>length(vertices(f.find(faces,key)))!=3))>0 {return [];}
    let source=matching(candidates,faces,quad,channel(before));
    if source==j.null() {
        let issue=j.object([m.text("reason","joined-tileset-sources-need-review"),d.member("candidates",m.strings([id]))]);
        return candidates.map(fn(v)=>d.member(d.text(v,"id"),d.overlay(v,[m.text("element",id),d.member("review",issue)])));
    }
    let keep=onFace(candidates,id).at_or(0,candidates.at_or(0,j.null()));
    let replacement=d.overlay(keep,[m.text("element",id),d.member("data",source)]);
    return candidates.map(fn(v)=>d.member(d.text(v,"id"),if v==keep {replacement} else {j.null()}));
}
pub fn joinSources(original:List<j.Json>,remapped:List<j.Json>,before:j.Json,after:j.Json,correspondence:j.Json)->List<j.Json> {
    if !src.sameMaterial(channel(before),channel(after)) {return remapped;}
    let sources=original.filter(fn(row)=>src.isSourceBinding(row));
    var editsMap:j.Json=j.object([]);
    for group in f.values(d.get(d.get(correspondence,"domains"),"faces"),"groups") {
        editsMap=d.overlay(editsMap,changesFor(group,sources,before,after));
    }
    let changes=editsMap;
    return remapped.map(fn(v)=>m.defaults(changes,d.text(v,"id"),v)).filter(fn(row)=>row!=j.null());
}
fn spread(map:j.Json,step:j.Json)->j.Json {
    var result:j.Json=map;
    for face in f.values(step,"faces") {
        for child in f.values(face,"triangles") {
            result=m.set(result,d.text(child,"face"),j.array(f.values(result,d.text(face,"sourceFace"))));
        }
    }
    return result;
}
fn discarded(row:j.Json,set:j.Json)->Bool {
    let kind=d.text(row,"kind");
    return kind=="material" || kind=="geometry-interpolation" ||
        ((kind=="shared-uv" || kind=="uv-interpolation") && src.sameMaterial(d.get(row,"set"),set));
}
fn priorFace(row:j.Json,materials:List<j.Json>,map:j.Json)->j.Json {
    let material=f.find(materials,d.text(row,"material"));
    let texture=d.get(material,"texture");
    return j.object([d.member("face",d.get(row,"id")),d.member("material",d.get(row,"material")),
        d.member("tileset",d.get(texture,"tileset")),d.member("bindings",j.array(f.values(map,d.text(row,"id"))))]);
}
fn status(row:j.Json,changed:List<String>)->j.Json {
    let issue=reviewed(row) || m.has(changed,d.text(row,"id"));
    return j.object([d.member("id",d.get(row,"id")),m.text("status",if issue {"needs-review"} else {"retained"})]);
}
fn union(first:List<String>,second:List<String>)->List<String> {
    var result:List<String>=first;
    for id in second {if !m.has(result,id) {result=result.concat([id]);}}
    return result;
}
// The JS Set of changed binding IDs is retained in insertion order.
record Preview {coverage:List<j.Json>,changed:List<String>,}
record State {map:j.Json,coverage:List<j.Json>,changed:List<String>,}
fn merge(state:State,step:j.Json,materials:List<j.Json>,set:j.Json)->State {
    let map=state.map;
    let kind=d.text(step,"kind");
    var changes:List<String>=state.changed;
    var coverage:List<j.Json>=state.coverage;
    let keep=d.text(step,"keep");
    let remove=d.text(step,"removedFace");
    let combined=f.values(map,keep).concat(f.values(map,remove));
    let keys=union([],f.ids(combined));
    let sources=keys.map(fn(id)=>f.find(combined,id));
    let discontinuous=length(f.values(step,"uvSets").filter(fn(v)=>src.sameMaterial(d.get(v,"set"),set) && src.truth(v,"discontinuous")))>0;
    let paint=length(f.values(step,"discarded").filter(fn(v)=>discarded(v,set)))>0;
    if (kind=="join-triangles" && discontinuous) || (kind=="merge-tiles" && paint) {changes=union(changes,keys);}
    if kind=="merge-tiles" {
        let prior=map;
        let changed=changes;
        let before=f.values(step,"before").map(fn(face)=>priorFace(face,materials,prior));
        let bindings=sources.map(fn(v)=>status(v,changed));
        coverage=coverage.concat([j.object([d.member("step",d.get(step,"index")),m.text("face",keep),d.member("uvSet",set),
            d.member("paintChanges",j.boolean(paint)),d.member("before",j.array(before)),d.member("bindings",j.array(bindings))])]);
    }
    let next=m.set(m.set(map,keep,j.array(sources)),remove,j.array([]));
    return State{map:next,coverage:coverage,changed:changes};
}
pub fn previewMerges(row:j.Json,steps:List<j.Json>)->Preview {
    let set=channel(d.get(row,"document"));
    let materials=f.values(row,"materials");
    var map:j.Json=j.object([]);
    for binding in f.values(row,"bindings") {
        if src.isSourceBinding(binding) {
            let id=d.text(binding,"element");
            map=m.set(map,id,j.array(f.values(map,id).concat([binding])));
        }
    }
    var changes:List<String>=[];
    var coverage:List<j.Json>=[];
    for step in steps {
        let kind=d.text(step,"kind");
        if kind=="split-quad" {map=spread(map,step);}
        if m.has(["merge-tiles","join-triangles","dissolve"],kind) {
            let result=merge(State{map:map,coverage:coverage,changed:changes},step,materials,set);
            changes=result.changed;
            map=result.map;
            coverage=result.coverage;
        }
    }
    return Preview{coverage:coverage,changed:changes};
}
