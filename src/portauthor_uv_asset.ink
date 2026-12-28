module Studio.AuthorUVAsset;
import "portauthor_assets.ink" as asset;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "portauthor_uv.ink" as u;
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
