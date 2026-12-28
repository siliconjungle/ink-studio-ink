module Studio.AuthorUVAssetTests;
import "../src/portauthor_uv_asset.ink" as a;
import "../src/portauthor_uv.ink" as u;
import "../src/portauthor_uv_pack.ink" as pack;
import "../src/portauthor_uv_edit.ink" as edit;
import "../src/portauthor_assets.ink" as asset;
import "../src/portauthor_document.ink" as d;
import "../src/portmesh_core.ink" as k;
import "std:json" as j;
fn numbers(ns:List<u32>)->j.Json {return j.array(ns.map(fn(n)=>j.number(d.token(f64_from_u32(n)))));}
fn recipe()->j.Json {
    let image=j.object([d.member("width",j.number("1")),d.member("height",j.number("1")),d.member("rgb",j.text("/wAA")),d.member("alpha",j.text("/w=="))]);
    let map=j.object([d.member("image",j.number("0")),d.member("wrap",j.array([j.text("repeat"),j.text("mirror")])),
        d.member("filter",j.text("nearest")),d.member("factor",numbers([1,1,1]))]);
    let tex=j.object([d.member("images",j.array([image])),d.member("uv",numbers([0,0,1,0,1,1,0,1])),
        d.member("maps",j.array([map])),d.member("faces",numbers([0,0]))]);
    return j.object([d.member("type",j.text("triangle-mesh")),d.member("positions",numbers([0,0,0,2,0,0,2,1,0,0,1,0])),
        d.member("triangles",numbers([0,1,2,0,2,3])),d.member("colors",j.array([numbers([1,0,0])])),
        d.member("faceColors",numbers([0,0])),d.member("texture",tex)]);
}
fn scale()->edit.Action {return edit.Action.Move(edit.Transform{..edit.transform(),scale:k.UV{x:0.5f64,y:0.5f64}});}
// Pinned assetMeshes.validate -> fromTriangles -> uv.plan({op:"transform",scale:[.5,.5]}) -> validate
fn scaled()->Result<a.Asset,String> {
    let base=a.open(recipe(),"panel","color",true,[])?;
    let selected=u.select(base.layout,"islands",["f/0"])?;
    return a.apply(base,selected.revision,[edit.retained(selected,scale())]);
}
fn roundtrip(result:a.Asset)->Result<Bool,String> {
    let texture=d.get(result.recipe,"texture");
    let next=a.open(result.recipe,"panel","color",false,[])?;
    return Ok(next.layout.revision=="oi-ratil6-1zzoli"&&result.layout.revision==next.layout.revision&&
        d.get(texture,"images")==d.get(d.get(recipe(),"texture"),"images")&&
        asset.numbers(d.get(texture,"uv"))==[0.25f64,0.25f64,0.75f64,0.25f64,0.75f64,0.75f64,0.25f64,0.75f64]);
}
fn test_asset_texture_roundtrip()->Bool {return scaled().fold(fn(q)=>roundtrip(q)==Ok(true),fn(e)=>false);}
fn split()->Result<Bool,String> {
    let base=a.open(recipe(),"panel","color",false,["linen","leather"])?;
    let op=edit.operation("islands",["f/0"],scale());
    let result=a.apply(base,base.layout.revision,[op]);
    return Ok(length(base.layout.islands)==2&&result.fold(fn(x)=>false,fn(e)=>e=="Split the shared asset vertex before writing distinct corner UVs"));
}
fn test_split_must_preserve_both_sides()->Bool {return split()==Ok(true);}
fn stale()->Result<Bool,String> {
    let base=a.open(recipe(),"panel","color",true,[])?;
    let selected=u.select(base.layout,"islands",["f/0"])?;
    let op=edit.retained(selected,scale());
    let planned=edit.plan(base.layout,selected.revision,[op,op]);
    return Ok(planned.fold(fn(q)=>false,fn(e)=>e=="UV selection from another mesh revision"));
}
fn test_reject_stale_second_edit()->Bool {return stale()==Ok(true);}
fn detailed()->j.Json {
    let tex=d.get(recipe(),"texture");
    let rgb=j.text("AAECAwQFBgcICQoL");
    let normal=j.object([d.member("uv",d.get(tex,"uv")),d.member("maps",d.get(tex,"maps")),d.member("faces",d.get(tex,"faces")),
        d.member("normals",rgb),d.member("tangents",j.text("AAECAwQFBgcICQoLDA0ODw=="))]);
    let layers=j.object([d.member("normal",normal)]);
    let full=d.overlay(tex,[d.member("tints",rgb),d.member("alphaTints",j.text("AAECAw==")),d.member("layers",layers)]);
    return d.overlay(recipe(),[d.member("texture",full)]);
}
fn expanded()->Result<a.Asset,String> {
    let base=a.open(detailed(),"panel","color",false,["linen","leather"])?;
    return a.applySplit(base,base.layout.revision,[edit.operation("islands",["f/0"],scale())]);
}
// The original assetMeshes.validate accepts both streams. Vertices 4 and 5
// carry the same normal, tangent and tint bytes as 0 and 2 respectively.
fn preserved(out:a.Asset)->Bool {
    let texture=d.get(out.recipe,"texture");
    let normal=d.get(d.get(texture,"layers"),"normal");
    return out.indices==[0,1,2,4,5,3]&&asset.validateMesh(out.recipe).error==""&&
        d.text(texture,"tints")=="AAECAwQFBgcICQoLAAECBgcI"&&d.text(texture,"alphaTints")=="AAECAwAC"&&
        d.text(normal,"tangents")=="AAECAwQFBgcICQoLDA0ODwABAgMICQoL"&&d.text(normal,"normals")==d.text(texture,"tints")&&
        d.get(normal,"uv")==numbers([0,0,1,0,1,1,0,1,0,0,1,1])&&
        asset.numbers(d.get(texture,"uv"))==[0.25f64,0.25f64,0.75f64,0.25f64,0.75f64,0.75f64,0f64,1f64,0f64,0f64,1f64,1f64];
}
fn test_split_asset_preserves_layers()->Bool {return expanded().fold(fn(q)=>preserved(q),fn(e)=>false);}
fn prepared()->Result<a.Prepared,String> {
    let base=a.open(detailed(),"panel","color",false,["linen","leather"])?;
    return a.prepare(base,base.layout.revision,pack.Options{..pack.defaults(),maxStretch:3f64,protectFaces:["f/1"]});
}
fn packed(q:a.Prepared)->Bool {
    let texture=d.get(q.asset.recipe,"texture");
    let normal=d.get(d.get(texture,"layers"),"normal");
    let coords=asset.numbers(d.get(texture,"uv"));
    return q.plan.canCommit&&q.asset.layout.revision=="qj-1bvqdpx-1yf94nl"&&q.plan.heldFaces==["f/1"]&&
        q.asset.indices==[0,1,2,4,5,3]&&coords.drop(6)==[0f64,1f64,0f64,0f64,1f64,1f64]&&
        coords.at_or(0,0f64)==2f64/63f64&&d.get(normal,"uv")==numbers([0,0,1,0,1,1,0,1,0,0,1,1])&&
        d.text(texture,"tints")=="AAECAwQFBgcICQoLAAECBgcI"&&asset.validateMesh(q.asset.recipe).error=="";
}
fn test_pack_protected_asset()->Bool {return prepared().fold(fn(q)=>packed(q),fn(e)=>false);}
