module Studio.DioramaLighting;
import "std:json" as j;
import "diorama_style.ink" as style;
import "diorama_data.ink" as schema;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "portauthor_properties.ink" as props;
import "portauthor_catalog.ink" as names;
import "portauthor_pack_catalog.ink" as catalog;
import "portauthor_pack_media.ink" as media;
import "portauthor_packages.ink" as pack;
import "portauthor_mutations.ink" as edits;

record Binding {settings:j.Json,identity:j.Json,}
record Resolved {source:j.Json,images:List<j.Json>,}
fn rewrite(row:j.Json,key:String,value:j.Json)->j.Json {return d.overlay(row,[d.member(key,value)]);}
fn parts(row:j.Json,keys:List<String>)->List<j.Member> {
    return keys.filter(fn(k)=>d.has(row,k)).map(fn(k)=>d.member(k,d.get(row,k)));
}
fn settings(base:j.Json,value:j.Json)->Result<j.Json,String> {
    if !d.has(value,"overrides") {return Ok(base);}
    let patch=d.get(value,"overrides");
    if !refs.only(patch,names.fields().concat(["look"])) || !refs.only(props.mapAt(patch,"look"),names.lookFields()) {
        return Err("Environment settings must use the portable environment or look fields");
    }
    return edits.merge(base,patch);
}
fn bind(raw:j.Json,table:catalog.Catalog)->Result<Binding,String> {
    let value=j.as_text(raw).fold(fn(k)=>j.object([d.member("asset",raw)]),fn(u)=>raw);
    let id=d.text(value,"asset");
    let revision=d.number(d.get(value,"revision"));
    if !refs.only(value,["asset","revision","overrides"]) || !media.owned(id,None) ||
        (d.has(value,"revision") && !pack.revision(revision)) {
        return Err("An environment binding needs an asset ID and optional positive pack revision");
    }
    let row=catalog.getEnvironment(table,id);
    if row==j.null() {return Err(string_concat("Unknown environment preset: ",id));}
    let installed=d.number(d.get(row,"revision"));
    if d.has(value,"revision") && revision!=installed {
        let start=string_concat("Environment preset ",string_concat(id," requires pack revision "));
        return Err(string_concat(string_concat(start,d.token(revision)),string_concat(", installed ",d.token(installed))));
    }
    let env=d.get(row,"environment");
    let source=settings(d.get(env,"settings"),value)?;
    let info=if d.has(env,"aesthetic") {parts(env,["label","aesthetic"])} else {[]};
    let kind=[d.member("id",j.text(id))].concat(parts(row,["pack","revision"])).concat(info);
    return Ok(Binding{settings:source,identity:j.object(kind)});
}
fn replaceImage(band:j.Json,image:j.Json)->j.Json {
    return rewrite(band,"image",j.object(parts(image,["width","height","pixels"])));
}
fn images(source:j.Json,packs:List<j.Json>)->Result<Resolved,String> {
    let links=media.references(source);
    if links.error!="" {return Err(links.error);}
    if length(refs.items(links.snapshot))==0 {return Ok(Resolved{source:source,images:[]});}
    let look=d.get(source,"look");
    let horizon=d.get(look,"horizonBands");
    var used:List<j.Json>=[];
    var bands:Buffer<j.Json>=Buffer.empty();
    var error:String="";
    for band in refs.items(d.get(horizon,"bands")) {
        let ref=d.get(band,"image");
        if d.has(ref,"asset") && error=="" {
            let result=media.requireImage(packs,ref);
            error=result.error;
            let row=result.snapshot;
            let image=d.get(row,"image");
            let id=d.text(image,"id");
            if length(used.filter(fn(u)=>d.text(u,"id")==id))==0 {
                used=used.concat([j.object([d.member("id",j.text(id))].concat(parts(row,["pack","revision"])))]);
            }
            bands=bands.push(replaceImage(band,image));
        } else {bands=bands.push(band);}
    }
    if error!="" {return Err(error);}
    let next=rewrite(horizon,"bands",j.array(bands.freeze()));
    return Ok(Resolved{source:rewrite(source,"look",rewrite(look,"horizonBands",next)),images:used});
}
// Asset settings and overrides merge recursively. The scene then replaces
// whole portable fields. A disabled look suppresses image references.
fn apply(target:j.Json,entry:Binding,table:catalog.Catalog)->Result<j.Json,String> {
    let local=d.get(target,"look");
    let inherited=d.get(entry.settings,"look");
    let look=if local==j.boolean(false) {local} else {d.overlay(inherited,d.fields(local))};
    let source=d.overlay(entry.settings,parts(target,names.fields()).concat([d.member("look",look)]));
    let resolved=images(source,table.packs)?;
    let row=resolved.source;
    if d.has(row,"skyReflections") && !schema.contains(["scene","material"],d.text(row,"skyReflections")) {
        return Err("Sky reflections must be scene or material");
    }
    if !d.has(row,"cloudField") && d.has(row,"cloudShadows") && d.get(row,"cloudShadows")!=j.boolean(false) {
        return Err("Cloud shadows need a cloud field");
    }
    if d.has(row,"cloudRepresentation") && !schema.contains(["auto","card","impostor","volume","off"],d.text(row,"cloudRepresentation")) {
        return Err("Invalid cloud representation");
    }
    let identity=rewrite(entry.identity,"images",j.array(resolved.images));
    return Ok(rewrite(d.overlay(target,d.fields(row)),"environmentSource",identity));
}
pub fn catalogFor(spec:j.Json)->Result<catalog.Catalog,String> {
    let raw=d.get(spec,"assetPacks");
    if d.has(spec,"assetPacks") && !refs.array(raw) {return Err("Expected an array of asset packs");}
    let index=catalog.create([],refs.items(raw));
    if index.error!="" {return Err(index.error);}
    return Ok(index);
}
pub fn finish(spec:j.Json,target:j.Json,table:catalog.Catalog)->Result<j.Json,String> {
    let raw=d.get(spec,"environmentPreset");
    if !d.has(spec,"environmentPreset") || raw==j.boolean(false) {return Ok(target);}
    let entry=bind(raw,table)?;
    return apply(target,entry,table);
}
// Resolves authoring data. Per-effect renderer compilers still own their
// detailed optical validation and the later material look expansion.
pub fn assemblyLighting(spec:j.Json)->Result<style.Style,String> {
    let picked=style.styleOf(spec,j.object([]))?;
    let valid:Result<style.Style,String>=picked.fold(fn(s)=>Ok(s),fn(u)=>Err("Cannot read properties of null (reading 'finish')"));
    let row=valid?;
    let table=catalogFor(spec)?;
    let result=finish(spec,row.finish,table)?;
    return Ok(style.Style{..row,finish:result});
}
