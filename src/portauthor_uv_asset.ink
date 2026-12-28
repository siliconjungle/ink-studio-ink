module Studio.AuthorUVAsset;
import "physics_deflate.ink" as encoding;
import "portauthor_assets.ink" as asset;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "portauthor_uv.ink" as u;
import "portauthor_uv_pack.ink" as pack;
import "portauthor_uv_edit.ink" as edit;
import "portmesh_core.ink" as k;
import "geometry_profile.ink" as profile;
import "rig.ink" as r;
import "std:json" as j;

// Asset recipes address UVs per vertex. Retain the original index stream
// so coincident vertices already split for a texture can be edited together
// without welding their normals, tangents, tints or unrelated layers.
record Asset {recipe:j.Json,channel:String,indices:List<u32>,layout:u.Layout,}
fn layer(texture:j.Json,channel:String)->j.Json {
    return if channel=="color" {texture} else {d.get(d.get(texture,"layers"),channel)};
}
fn pair(values:List<f64>,i:u32)->k.UV {return k.UV{x:values.at_or(2*i,0f64),y:values.at_or(2*i+1,0f64)};}
fn input(recipe:j.Json,id:String,channel:String,join:Bool,materials:List<String>)->Result<u.Import,String> {
    let view=asset.validateMesh(recipe);
    if view.error!="" {return Err(view.error);}
    let map=layer(d.get(recipe,"texture"),channel);
    if !d.has(map,"uv") {return Err("Choose an existing asset texture layer");}
    let coords=asset.numbers(d.get(map,"uv"));
    let positions=asset.points(asset.numbers(d.get(recipe,"positions")));
    let points=positions.map(fn(q)=>r.point(q.at_or(0,0f64),q.at_or(1,0f64),q.at_or(2,0f64)));
    let indices=asset.numbers(d.get(recipe,"triangles")).map(fn(n)=>asset.word(n));
    let input=u.input(id,points,indices,indices.map(fn(i)=>pair(coords,i)));
    return Ok(u.Import{..input,join:join,materials:materials});
}
pub fn open(recipe:j.Json,id:String,channel:String,join:Bool,materials:List<String>)->Result<Asset,String> {
    let spec=input(recipe,id,channel,join,materials)?;
    let mesh=u.fromTriangles(spec)?;
    let layout=u.inspect(mesh,[])?;
    return Ok(Asset{recipe:recipe,channel:channel,indices:spec.indices,layout:layout});
}
fn replace(texture:j.Json,channel:String,uv:j.Json)->j.Json {
    let updated=d.overlay(layer(texture,channel),[d.member("uv",uv)]);
    if channel=="color" {return updated;}
    let layers=d.overlay(d.get(texture,"layers"),[d.member(channel,updated)]);
    return d.overlay(texture,[d.member("layers",layers)]);
}
fn coordinates(indices:List<u32>,layout:u.Layout,raw:j.Json)->Result<j.Json,String> {
    let original=refs.items(raw);
    var out:Buffer<j.Json>=buffer_fill(length(original),j.null());
    for i in profile.indices(length(original)) {out=out.set(i,original.at_or(i,j.null()));}
    var seen:Map<u32,Bool>=Map.empty();
    var valid:Bool=true;
    let points=layout.corners.map(fn(c)=>c.uv);
    for i in profile.indices(length(indices)) {
        let j0=indices.at_or(i,0)*2;
        let point=k.uvAt(points,i);
        let x=j.number(d.token(point.x));
        let y=j.number(d.token(point.y));
        if seen.get_or(j0,false) {
            valid=valid&&out.at_or(j0,j.null())==x&&out.at_or(j0+1,j.null())==y;
        } else {
            seen=seen.set(j0,true);
            out=out.set(j0,x).set(j0+1,y);
        }
    }
    if !valid {return Err("Split the shared asset vertex before writing distinct corner UVs");}
    return Ok(j.array(out.freeze()));
}
fn write(a:Asset,layout:u.Layout)->Result<Asset,String> {
    let texture=d.get(a.recipe,"texture");
    let uv=coordinates(a.indices,layout,d.get(layer(texture,a.channel),"uv"))?;
    let recipe=d.overlay(a.recipe,[d.member("texture",replace(texture,a.channel,uv))]);
    // Only normalized coordinate values changed. All validated stream lengths and indices are unchanged.
    return Ok(Asset{..a,recipe:recipe,layout:layout});
}
pub fn apply(a:Asset,revision:String,ops:List<edit.Operation>)->Result<Asset,String> {
    let plan=edit.plan(a.layout,revision,ops)?;
    if !plan.canCommit {return Err("Conflicting UV edits cannot be written to the asset");}
    return write(a,plan.layout);
}

// Split only vertices whose corner UVs diverge. The first variant retains
// its old index and new variants are appended in triangle stream order.
record Split {sources:List<u32>,indices:List<u32>,}
fn split(a:Asset,layout:u.Layout)->Split {
    let count=quot_or(length(refs.items(d.get(a.recipe,"positions"))),3,0);
    var sources:Buffer<u32>=Buffer.empty();
    for i in profile.indices(count) {sources=sources.push(i);}
    var variants:Map<u32,List<u32>>=Map.empty();
    var coords:Buffer<k.UV>=buffer_fill(count+length(a.indices),k.UV{x:0f64,y:0f64});
    var indices:Buffer<u32>=Buffer.empty();
    let values=layout.corners.map(fn(c)=>c.uv);
    for i in profile.indices(length(a.indices)) {
        let old=a.indices.at_or(i,0);
        let q=k.uvAt(values,i);
        let slots=variants.get_or(old,[]);
        var next:u32=count+length(a.indices);
        for slot in slots {if coords.at_or(slot,q)==q {next=slot;}}
        if next>=count+length(a.indices) {
            next=if length(slots)==0 {old} else {sources.len()};
            if next!=old {sources=sources.push(old);}
            coords=coords.set(next,q);
            variants=variants.set(old,slots.concat([next]));
        }
        indices=indices.push(next);
    }
    return Split{sources:sources.freeze(),indices:indices.freeze()};
}
fn remap(values:j.Json,ids:List<u32>,width:u32)->j.Json {
    let source=refs.items(values);
    return j.array(profile.indices(length(ids)*width).map(fn(i)=>source.at_or(
        width*ids.at_or(quot_or(i,width,0),0)+rem_or(i,width,0),j.null())));
}
fn bytes(row:j.Json,key:String,width:u32,ids:List<u32>)->j.Json {
    if !d.has(row,key) {return row;}
    let text=d.text(row,key);
    let data=profile.indices(length(ids)*width).map(fn(i)=>asset.octet(text,
        width*ids.at_or(quot_or(i,width,0),0)+rem_or(i,width,0)));
    return d.overlay(row,[d.member(key,j.text(encoding.base64(data)))]);
}
fn copyLayer(row:j.Json,ids:List<u32>,normal:Bool)->j.Json {
    let base=d.overlay(row,[d.member("uv",remap(d.get(row,"uv"),ids,2))]);
    if !normal {return base;}
    return bytes(bytes(base,"normals",3,ids),"tangents",4,ids);
}
fn textureStreams(texture:j.Json,ids:List<u32>)->j.Json {
    let base=bytes(bytes(copyLayer(texture,ids,false),"tints",3,ids),"alphaTints",1,ids);
    if !d.has(texture,"layers") {return base;}
    let rows=d.fields(d.get(texture,"layers"));
    let layers=rows.map(fn(q)=>d.member(q.key,copyLayer(q.value,ids,q.key=="normal")));
    return d.overlay(base,[d.member("layers",j.object(layers))]);
}
fn expanded(a:Asset,layout:u.Layout)->Result<Asset,String> {
    let remapped=split(a,layout);
    let ids=remapped.sources;
    if length(ids)>3072 {return Err("Seam splits exceed the asset vertex budget");}
    if length(ids)*3==length(refs.items(d.get(a.recipe,"positions"))) {return write(a,layout);}
    let texture=textureStreams(d.get(a.recipe,"texture"),ids);
    let triangles=j.array(remapped.indices.map(fn(i)=>j.number(d.token(f64_from_u32(i)))));
    let mesh=d.overlay(a.recipe,[d.member("positions",remap(d.get(a.recipe,"positions"),ids,3)),
        d.member("triangles",triangles),d.member("texture",texture)]);
    return write(Asset{..a,recipe:mesh,indices:remapped.indices},layout);
}
pub fn applySplit(a:Asset,revision:String,ops:List<edit.Operation>)->Result<Asset,String> {
    let plan=edit.plan(a.layout,revision,ops)?;
    if !plan.canCommit {return Err("Conflicting UV edits cannot be written to the asset");}
    return expanded(a,plan.layout);
}

// A triangle recipe has no tile-layout field. Return the page assignments
// beside the edited recipe for baking. Do not resample or overwrite images.
record Prepared {asset:Asset,plan:pack.Plan,}
pub fn prepare(a:Asset,revision:String,options:pack.Options)->Result<Prepared,String> {
    let result=pack.prepare(a.layout,revision,options)?;
    if !result.canCommit {return Ok(Prepared{asset:a,plan:result});}
    let next=expanded(a,result.layout)?;
    return Ok(Prepared{asset:next,plan:result});
}
