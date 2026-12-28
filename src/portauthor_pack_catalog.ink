module StudioAuthorPackCatalog;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as a;
import "portauthor_families.ink" as f;
import "portauthor_packages.ink" as p;
import "portauthor_packs.ink" as packs;
import "portauthor_records.ink" as records;
import "portauthor_properties.ink" as props;
import "portauthor_json.ink" as safe;

record Catalog {packs:List<j.Json>,families:List<j.Json>,looks:List<j.Json>,materials:List<j.Json>,environments:List<j.Json>,environmentImages:List<j.Json>,error:String,}
record Selection {families:List<j.Json>,missing:List<String>,replacements:j.Json,resolved:j.Json,error:String,}
fn failure(error:String)->Catalog {
    return Catalog{packs:[],families:[],looks:[],materials:[],environments:[],environmentImages:[],error:error};
}
fn invalid(error:String)->Selection {
    return Selection{families:[],missing:[],replacements:j.object([]),resolved:j.object([]),error:error};
}
pub fn owner(catalog:Catalog,id:String)->j.Json {
    let name=packs.owner(catalog.packs,id);
    return if name=="" {j.null()} else {j.text(name)};
}
pub fn get(catalog:Catalog,id:String)->j.Json {return f.find(catalog.families,id);}
fn entry(rows:List<j.Json>,key:String,id:String)->j.Json {
    return rows.filter(fn(v)=>d.text(d.get(v,key),"id")==id).at_or(0,j.null());
}
pub fn getLook(catalog:Catalog,id:String)->j.Json {return entry(catalog.looks,"look",id);}
pub fn getMaterial(catalog:Catalog,id:String)->j.Json {return entry(catalog.materials,"material",id);}
pub fn getEnvironment(catalog:Catalog,id:String)->j.Json {return entry(catalog.environments,"environment",id);}
pub fn getEnvironmentImage(catalog:Catalog,id:String)->j.Json {return entry(catalog.environmentImages,"image",id);}
fn entries(rows:List<j.Json>,kind:String,key:String)->List<j.Json> {
    var output:Buffer<j.Json>=Buffer.empty();
    for pack in rows {
        for value in f.values(pack,kind) {
            output=output.push(j.object([d.member(key,value),d.member("pack",d.get(pack,"id")),d.member("revision",d.get(pack,"revision"))]));
        }
    }
    return output.freeze();
}
fn resolveMap(map:j.Json)->d.View {
    let keys=props.keys(map);
    let targets=keys.map(fn(key)=>d.text(map,key));
    let names=keys.concat(targets);
    let links=targets.map(fn(id)=>p.Link{next:a.slot(names,id),valid:true});
    let ends=keys.map_indexed(fn(i)=>fn(k)=>p.resolve(links,i));
    if length(ends.filter(fn(q)=>q.code!=0))!=0 {return f.fail("Cyclic asset replacement");}
    let terminal=ends.map(fn(end)=>names.at_or(end.index,""));
    return f.ok(j.object(keys.map_indexed(fn(i)=>fn(key)=>d.member(key,j.text(terminal.at_or(i,""))))));
}
pub fn compile(catalog:Catalog,enabled:List<String>)->Selection {
    if catalog.error!="" {return invalid(catalog.error);}
    if length(enabled.filter(fn(k)=>!p.identifier(a.bytes(k),false)))!=0 || !p.distinct(enabled.map(fn(k)=>a.slot(enabled,k))) {
        return invalid("Asset pack selection needs unique IDs");
    }
    var map:j.Json=j.object([]);
    var missing:Buffer<String>=Buffer.empty();
    for id in enabled {
        let row=f.find(catalog.packs,id);
        if row==j.null() {missing=missing.push(id);}
        else {map=d.overlay(map,d.fields(d.get(row,"replacements")));}
    }
    let resolved=resolveMap(map);
    if resolved.error!="" {return invalid(resolved.error);}
    return Selection{families:catalog.families,missing:missing.freeze(),replacements:map,resolved:resolved.snapshot,error:""};
}
pub fn resolve(active:Selection,id:String)->j.Json {
    return f.find(active.families,if d.has(active.resolved,id) {d.text(active.resolved,id)} else {id});
}
pub fn chooseVariant(active:Selection,id:String,key:String,seed:Option<f64>,variant:String)->j.Json {
    let rows=f.values(resolve(active,id),"variants");
    let requested=f.find(rows,variant);
    if requested!=j.null() || length(rows)==0 {return requested;}
    let i=p.weighted(rows.map(fn(row)=>f.number(row,"weight")),records.hashText(key,seed));
    return rows.at_or(i,j.null());
}
fn check(catalog:Catalog,pack:j.Json)->String {
    var error:String="";
    for pair in d.fields(d.get(pack,"replacements")) {
        let to=f.string(pair.value);
        if error=="" && !f.compatible(get(catalog,pair.key),get(catalog,to)) {
            error=string_concat(string_concat("Incompatible asset replacement: ",pair.key),string_concat(" → ",to));
        }
    }
    if error!="" {return error;}
    return compile(catalog,[d.text(pack,"id")]).error;
}
pub fn create(base:List<j.Json>,raw:List<j.Json>)->Catalog {
    let issue=safe.check(j.array(base));
    if issue!="" {return failure(issue);}
    let initial=packs.category(base,"families","","Duplicate family: ");
    if initial.error!="" {return failure(initial.error);}
    let indexed=packs.index(raw);
    if indexed.error!="" {return failure(indexed.error);}
    let rows=a.items(indexed.snapshot);
    var families:List<j.Json>=a.items(initial.snapshot);
    var error:String="";
    for pack in rows {
        for family in f.values(pack,"families") {
            let id=d.text(family,"id");
            if error=="" && f.find(families,id)!=j.null() {error=string_concat("Duplicate asset family: ",id);}
            families=families.concat([family]);
        }
    }
    if error!="" {return failure(error);}
    let catalog=Catalog{packs:rows,families:families,looks:entries(rows,"looks","look"),materials:entries(rows,"materials","material"),
        environments:entries(rows,"environments","environment"),environmentImages:entries(rows,"environmentImages","image"),error:""};
    for pack in rows {if error=="" {error=check(catalog,pack);}}
    let keys=f.ids(rows);
    for pack in rows {if error=="" {error=packs.dependencies(pack,rows,keys).error;}}
    return if error!="" {failure(error)} else {catalog};
}
