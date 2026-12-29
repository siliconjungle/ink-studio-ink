module Studio.ShadeBook;

import "std:json" as j;
import "pixel_values.ink" as v;
import "portauthor_document.ink" as d;
import "portauthor_records.ink" as records;
import "portauthor_references.ink" as refs;
import "shade_paint.ink" as p;
import "shade_keys.ink" as keys;

// Public names follow Object.keys. The solved entries follow the depth-first
// dependency order so snapshots can restore aliases without another RGB fit.
record Named {name:String,paint:p.Paint,}
record Book {names:List<String>,solved:List<Named>,}
record Recipe {paint:j.Json,weight:f64,}
record Work {batch:p.Batch,solved:List<Named>,}
record Mix {batch:p.Batch,components:List<p.Component>,}

fn find(solved:List<Named>,key:String)->Option<p.Paint> {
    return foldl(solved,None,fn(row)=>fn(prior)=>if row.name==key {Some(row.paint)} else {prior});
}
pub fn get(shelf:Book,name:String)->Result<p.Paint,String> {
    return match find(shelf.solved,name) {
        Some(paint)=>Ok(paint),
        None=>Err(string_concat("Paint: unknown book swatch: ",name)),
    };
}
fn resolve(solved:List<Named>,batch:p.Batch,raw:j.Json)->Result<p.Resolved,String> {
    return match find(solved,v.text(raw)) {
        Some(paint)=>Ok(p.Resolved{paint:paint,batch:batch}),
        None=>p.resolve(batch,raw),
    };
}
fn weighted(raw:j.Json)->Bool {
    return d.has(raw,"paint") && v.only(v.fields(raw),["paint","weight"]);
}
fn recipe(raw:j.Json)->Recipe {
    if !weighted(raw) {return Recipe{paint:raw,weight:1f64};}
    let weight=d.get(raw,"weight");
    return Recipe{paint:d.get(raw,"paint"),weight:if weight==j.null() {1f64} else {v.number(weight)}};
}
fn add(solved:List<Named>,current:Result<Mix,String>,raw:j.Json)->Result<Mix,String> {
    let old=current?;
    let item=recipe(raw);
    let prepared=resolve(solved,old.batch,item.paint)?;
    return Ok(Mix{batch:prepared.batch,components:old.components.concat([p.component(prepared.paint,item.weight)])});
}
fn prepare(work:Work,entries:List<j.Json>,name:String)->Result<p.Resolved,String> {
    if length(entries)==0 || length(entries)>64 {
        return Err("Paint: mix needs 1–64 paints");
    }
    var progress:Result<Mix,String>=Ok(Mix{batch:work.batch,components:[]});
    for item in entries {progress=add(work.solved,progress,item);}
    let ready=progress?;
    let paint=p.mixEntries(ready.batch.observer,ready.components,name)?;
    return Ok(p.Resolved{paint:paint,batch:ready.batch});
}
pub fn mix(shelf:Book,entries:List<j.Json>)->Result<p.Paint,String> {
    let prepared=prepare(Work{solved:shelf.solved,batch:p.batch()},entries,"Mixture")?;
    return Ok(prepared.paint);
}
// The document form of KIT.paint.mix accepts bare swatches, weighted
// definitions, and coefficient snapshots in the same list.
pub fn mixDocument(raw:j.Json,options:j.Json)->Result<p.Paint,String> {
    if !d.object(options) || !v.only(v.fields(options),["name"]) {return Err("Paint: mix needs 1–64 paints");}
    let name=if d.has(options,"name") {d.text(options,"name")} else {"Mixture"};
    let prepared=prepare(Work{solved:[],batch:p.batch()},v.items(raw),name)?;
    return Ok(prepared.paint);
}
fn namedMix(raw:j.Json)->Bool {
    return v.only(v.fields(raw),["mix"]) && j.elements(d.get(raw,"mix")).fold(fn(items)=>true,fn(e)=>false);
}
fn edges(raw:j.Json,names:List<String>)->List<u32> {
    let entries=if namedMix(raw) {v.items(d.get(raw,"mix")).map(fn(item)=>d.get(item,"paint"))} else {[raw]};
    return entries.map(fn(value)=>refs.slot(names,v.text(value))).filter(fn(slot)=>slot<length(names));
}
// Emit the component reads and final mix as separate steps. A 256-entry
// dependency chain and an inline spectrum both evaluate at constant depth.
enum Step {Bind(j.Member),Read(j.Json),Blend(String),Invalid,}
record Build {work:Work,components:List<p.Component>,}
fn steps(rows:List<j.Member>,order:List<u32>)->List<Step> {
    var out:Buffer<Step>=Buffer.empty();
    for slot in order {
        let row=rows.at_or(slot,d.member("",j.null()));
        if namedMix(row.value) {
            let entries=v.items(d.get(row.value,"mix"));
            if length(entries)==0 || length(entries)>64 {out=out.push(Step.Invalid);}
            else {
                for raw in entries {out=out.push(Step.Read(raw));}
                out=out.push(Step.Blend(row.key));
            }
        } else {out=out.push(Step.Bind(row));}
    }
    return out.freeze();
}
fn store(work:Work,name:String,item:p.Resolved)->Build {
    let solved=work.solved.concat([Named{name:name,paint:item.paint}]);
    return Build{work:Work{batch:item.batch,solved:solved},components:[]};
}
fn bind(work:Work,row:j.Member)->Result<Build,String> {
    let item=resolve(work.solved,work.batch,row.value)?;
    return Ok(store(work,row.key,item));
}
fn read(build:Build,raw:j.Json)->Result<Build,String> {
    if !weighted(raw) {return Err("Paint: invalid recipe component");}
    let item=recipe(raw);
    let prepared=resolve(build.work.solved,build.work.batch,item.paint)?;
    let work=Work{..build.work,batch:prepared.batch};
    return Ok(Build{work:work,components:build.components.concat([p.component(prepared.paint,item.weight)])});
}
fn blend(build:Build,name:String)->Result<Build,String> {
    let batch=build.work.batch;
    let paint=p.mixEntries(batch.observer,build.components,name)?;
    return Ok(store(build.work,name,p.Resolved{paint:paint,batch:batch}));
}
fn next(current:Result<Build,String>,step:Step)->Result<Build,String> {
    let build=current?;
    return match step {
        Step.Bind(row)=>bind(build.work,row),
        Step.Read(raw)=>read(build,raw),
        Step.Blend(name)=>blend(build,name),
        Step.Invalid=>Err("Paint: invalid named mixture"),
    };
}
fn buildBook(names:List<String>,operations:List<Step>)->Result<Book,String> {
    var current:Result<Build,String>=Ok(Build{work:Work{solved:[],batch:p.batch()},components:[]});
    for step in operations {current=next(current,step);}
    let result=current?;
    return Ok(Book{names:names,solved:result.work.solved});
}
pub fn book(input:j.Json)->Result<Book,String> {
    let raw=v.fields(input);
    if length(raw)==0 || length(raw)>256 || length(raw.filter(fn(row)=>!p.named(row.key)))>0 {
        return Err("Paint: book needs 1–256 named swatches");
    }
    let rows=keys.ordered(raw);
    let names=rows.map(fn(row)=>row.key);
    let graph=records.dependencies(rows.map(fn(row)=>edges(row.value,names)));
    if length(graph.cycle)>0 {
        let back=graph.cycle.at_or(length(graph.cycle)-1,0);
        return Err(string_concat("Paint: cyclic swatch recipe: ",names.at_or(back,"")));
    }
    return buildBook(names,steps(rows,graph.order));
}
fn numbers(values:List<f64>)->j.Json {
    return j.array(values.map(fn(x)=>j.number(d.token(x))));
}
pub fn document(data:p.Snapshot)->j.Json {
    return j.object([d.member("name",j.text(data.name)),d.member("absorption",numbers(data.absorption)),
        d.member("scattering",numbers(data.scattering))]);
}
pub fn snapshot(shelf:Book)->j.Json {
    let entries=shelf.solved.map(fn(row)=>d.member(row.name,document(p.snapshot(row.paint))));
    return j.object(keys.ordered(entries));
}
