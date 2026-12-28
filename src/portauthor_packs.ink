module StudioAuthorPacks;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as a;
import "portauthor_families.ink" as f;
import "portauthor_packages.ink" as p;
import "portauthor_pack_media.ink" as media;
import "portauthor_properties.ink" as props;
import "portauthor_json.ink" as safe;
import "portauthor_records.ink" as records;

fn size(row:j.Json,key:String)->f64 {return f64_from_u32(length(f.values(row,key)));}
fn validate(row:j.Json,kind:String,pack:String)->d.View {
    if kind=="families" {return f.family(row);}
    if kind=="environments" {return media.definition(row,Some(pack));}
    if kind=="environmentImages" {return media.image(row,Some(pack));}
    if kind=="materials" {return media.material(row,pack);}
    return media.look(row,pack);
}
fn ordered(views:List<d.View>,duplicate:String,suffix:Option<String>)->d.View {
    let rows=views.map(fn(v)=>v.snapshot);
    let keys=f.ids(rows);
    var index:u32=0;
    var error:String="";
    for value in views {
        let id=keys.at_or(index,"");
        if error=="" {
            error=value.error;
            if error=="" && a.slot(keys,id)<index {error=string_concat(duplicate,suffix.fold(fn(s)=>s,fn(unit)=>id));}
        }
        index=index+1;
    }
    if error!="" {return f.fail(error);}
    return f.ok(j.array(rows));
}
fn category(rows:List<j.Json>,kind:String,pack:String,duplicate:String)->d.View {
    let entries=rows.map(fn(row)=>validate(row,kind,pack));
    return ordered(entries,duplicate,if kind=="families" {None} else {Some(pack)});
}
fn families(row:j.Json,id:String)->d.View {
    let group=category(f.values(row,"families"),"families",id,"Duplicate family: ");
    if group.error!="" {return group;}
    let keys=f.ids(a.items(group.snapshot));
    let invalid=keys.filter(fn(key)=>!media.owned(key,Some(id)));
    if length(invalid)>0 {return f.fail(string_concat("Asset family must be namespaced by its pack: ",invalid.at_or(0,"")));}
    let raw=d.get(row,"replacements");
    let map=if raw==j.null() {j.object([])} else {raw};
    if !d.object(map) {return f.fail("Pack replacements must be a map");}
    if length(d.fields(map).filter(fn(q)=>props.blank(q.key) || a.slot(keys,f.string(q.value))==length(keys)))>0 {
        return f.fail("Replacement must name a family in its own pack");
    }
    let title=f.label(d.text(row,"title"),100);
    return f.ok(j.object([d.member("format",j.text("ink-studio/asset-pack")),d.member("version",j.number("1")),d.member("id",j.text(id)),
        d.member("revision",d.get(row,"revision")),d.member("title",j.text(title)),d.member("families",group.snapshot),d.member("replacements",map)]));
}
fn attach(base:d.View,row:j.Json,key:String,duplicate:String)->d.View {
    let rows=f.values(row,key);
    if base.error!="" || length(rows)==0 {return base;}
    let group=category(rows,key,d.text(row,"id"),duplicate);
    if group.error!="" {return group;}
    if key=="environmentImages" && !p.withinBudget(rows.map(fn(v)=>[f.number(v,"width"),f.number(v,"height")])) {
        return f.fail("Environment images exceed the pack pixel budget");
    }
    return f.ok(d.overlay(base.snapshot,[d.member(key,group.snapshot)]));
}
// Image byte arrays can have millions of elements. Traverse by container
// and materialize diagnostic paths only for malformed JSON.
record Check {pending:List<j.Json>,valid:Bool,}
fn scan(state:Check)->Check {
    let value=state.pending.at_or(0,j.null());
    let fields=d.fields(value);
    let children=a.items(value).concat(fields.map(fn(pair)=>pair.value));
    var valid:Bool=length(fields.filter(fn(pair)=>!records.safe(pair.key)))==0;
    var nested:Buffer<j.Json>=Buffer.empty();
    for child in children {
        if a.array(child) || d.object(child) {nested=nested.push(child);}
        else {valid=valid && j.as_number(child).fold(fn(token)=>is_finite(d.number(child)),fn(e)=>true);}
    }
    return Check{pending:nested.freeze().concat(state.pending.drop(1)),valid:valid};
}
fn checked(row:j.Json)->Bool {
    let start=Check{pending:[row],valid:true};
    let done=repeat_until(4294967295,start,fn(q)=>!q.valid || length(q.pending)==0,fn(i)=>fn(q)=>scan(q));
    return done.valid && length(done.pending)==0;
}
pub fn manifest(row:j.Json)->d.View {
    if !checked(row) {return f.fail(safe.check(row));}
    let id=d.text(row,"id");
    if d.text(row,"format")!="ink-studio/asset-pack" || f.number(row,"version")!=1f64 || !p.identifier(a.bytes(id),false) ||
        !p.revision(f.number(row,"revision")) || f.label(d.text(row,"title"),100)=="" {return f.fail("Invalid versioned asset pack");}
    let keys=["families","looks","materials","environments","environmentImages"];
    if length(keys.filter(fn(k)=>d.has(row,k) && !a.array(d.get(row,k))))>0 ||
        !p.limits(size(row,"families"),size(row,"looks"),size(row,"materials"),size(row,"environments"),size(row,"environmentImages")) {
        return f.fail("An asset pack needs families, looks, materials, environments or environment images");
    }
    let looks=attach(families(row,id),row,"looks","Duplicate look asset in ");
    let materials=attach(looks,row,"materials","Duplicate physical material in ");
    let env=attach(materials,row,"environments","Duplicate environment preset in ");
    return attach(env,row,"environmentImages","Duplicate environment image in ");
}
fn index(raw:List<j.Json>)->d.View {
    let views=raw.map(fn(row)=>manifest(row));
    return ordered(views,"Duplicate asset pack: ",None);
}
fn owner(packs:List<j.Json>,id:String)->String {
    let key=media.namespace(id);
    let pack=f.find(packs,key);
    return if f.find(f.values(pack,"families"),id)==j.null() {""} else {key};
}
record Dependencies {edges:List<u32>,error:String,}
fn dependencies(pack:j.Json,packs:List<j.Json>,keys:List<String>)->Dependencies {
    var edges:Buffer<u32>=Buffer.empty();
    var error:String="";
    for source in props.keys(d.get(pack,"replacements")) {
        let dependency=owner(packs,source);
        if dependency!="" {edges=edges.push(a.slot(keys,dependency));}
    }
    for env in f.values(pack,"environments") {
        let refs=media.references(d.get(env,"settings"));
        for ref in a.items(refs.snapshot) {
            if error=="" {
                let result=media.requireImage(packs,ref);
                error=result.error;
                if error=="" {edges=edges.push(a.slot(keys,d.text(result.snapshot,"pack")));}
            }
        }
    }
    return Dependencies{edges:edges.freeze(),error:error};
}
pub fn bundle(raw:List<j.Json>,ids:Option<List<String>>)->d.View {
    let normalized=index(raw);
    if normalized.error!="" {return normalized;}
    let packs=a.items(normalized.snapshot);
    let keys=f.ids(packs);
    let names=ids.fold(fn(v)=>v,fn(unit)=>keys);
    let selected=names.map(fn(k)=>a.slot(keys,k));
    if length(selected.filter(fn(i)=>i>=length(keys)))>0 || !p.distinct(names.map(fn(k)=>a.slot(names,k))) {
        return f.fail("Bundle selection needs unique installed pack IDs");
    }
    if length(selected)==0 {return f.fail("An asset bundle needs at least one pack");}
    let links=packs.map(fn(pack)=>dependencies(pack,packs,keys));
    let closure=p.bundle(selected,links.map(fn(q)=>q.edges));
    let errors=closure.read.map(fn(i)=>links.at_or(i,Dependencies{edges:[],error:""}).error).filter(fn(v)=>v!="");
    if length(errors)>0 {return f.fail(errors.at_or(0,""));}
    let rows=closure.packs.map(fn(i)=>packs.at_or(i,j.null()));
    return f.ok(j.object([d.member("format",j.text("ink-studio/asset-bundle")),d.member("version",j.number("1")),d.member("packs",j.array(rows))]));
}

// Canonical equality ignores object field order, never array order.
record Pair {left:j.Json,right:j.Json,}
record Scan {pending:List<Pair>,same:Bool,}
fn compare(state:Scan)->Scan {
    let pair=state.pending.at_or(0,Pair{left:j.null(),right:j.null()});
    let x=pair.left;
    let y=pair.right;
    let tail=state.pending.drop(1);
    if props.same(x,y) {return Scan{pending:tail,same:true};}
    if a.array(x) && a.array(y) {
        let items=a.items(y);
        let next=a.items(x).map_indexed(fn(i)=>fn(v)=>Pair{left:v,right:items.at_or(i,j.null())});
        return Scan{pending:next.concat(tail),same:length(next)==length(items)};
    }
    if d.object(x) && d.object(y) && length(d.fields(x))==length(d.fields(y)) {
        let next=d.fields(x).filter(fn(q)=>d.has(y,q.key)).map(fn(q)=>Pair{left:q.value,right:d.get(y,q.key)});
        return Scan{pending:next.concat(tail),same:length(next)==length(d.fields(x))};
    }
    return Scan{pending:[],same:false};
}
fn equal(x:j.Json,y:j.Json)->Bool {
    let start=Scan{pending:[Pair{left:x,right:y}],same:true};
    let result=repeat_until(4294967295,start,fn(s)=>!s.same || length(s.pending)==0,fn(i)=>fn(s)=>compare(s));
    return result.same && length(result.pending)==0;
}
record Merge {packs:List<j.Json>,added:List<String>,updated:List<String>,unchanged:List<String>,keptNewer:List<String>,error:String,}
fn report(packs:List<j.Json>,error:String)->Merge {
    return Merge{packs:packs,added:[],updated:[],unchanged:[],keptNewer:[],error:error};
}
fn incoming(value:j.Json)->d.View {
    if d.text(value,"format")!="ink-studio/asset-bundle" {
        let row=manifest(value);
        if row.error!="" {return row;}
        return f.ok(j.array([row.snapshot]));
    }
    let rows=f.values(value,"packs");
    if f.number(value,"version")!=1f64 || length(rows)==0 {return f.fail("Invalid versioned asset bundle");}
    return index(rows);
}
fn replace(rows:List<j.Json>,value:j.Json)->List<j.Json> {
    return rows.map(fn(v)=>if d.text(v,"id")==d.text(value,"id") {value} else {v});
}
fn apply(state:Merge,row:j.Json)->Merge {
    let key=d.text(row,"id");
    let old=f.find(state.packs,key);
    let rev=f.number(row,"revision");
    let action=p.revisionAction(old!=j.null(),f.number(old,"revision"),rev);
    if action=="added" {return Merge{..state,packs:state.packs.concat([row]),added:state.added.concat([key])};}
    if action=="updated" {return Merge{..state,packs:replace(state.packs,row),updated:state.updated.concat([key])};}
    if action=="keptNewer" {return Merge{..state,keptNewer:state.keptNewer.concat([key])};}
    if !equal(old,row) {
        let msg=string_concat(string_concat("Conflicting content for ",key)," revision ");
        return report([],string_concat(msg,d.token(rev)));
    }
    return Merge{..state,unchanged:state.unchanged.concat([key])};
}
pub fn merge(installed:List<j.Json>,value:j.Json)->Merge {
    let old=index(installed);
    if old.error!="" {return report(installed,old.error);}
    return mergeNormalized(a.items(old.snapshot),value);
}
// The story loader already holds normalized manifests after each file.
fn mergeNormalized(installed:List<j.Json>,value:j.Json)->Merge {
    let next=incoming(value);
    if next.error!="" {return report(installed,next.error);}
    var result:Merge=report(installed,"");
    for row in a.items(next.snapshot) {
        if result.error=="" {result=apply(result,row);}
    }
    return if result.error=="" {result} else {report(installed,result.error)};
}
