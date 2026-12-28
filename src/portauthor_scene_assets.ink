module StudioAuthorSceneAssets;
import "std:json" as j;
import "js_math.ink" as math;
import "portauthor_pack_catalog.ink" as cat;
import "portauthor_pack_media.ink" as media;
import "portauthor_packages.ink" as packages;
import "portauthor_properties.ink" as props;
import "portauthor_scene_links.ink" as links;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as a;
import "portauthor_assets.ink" as assets;
import "portauthor_families.ink" as f;
import "portauthor_pack_edits.ink" as edits;
import "portauthor_packs.ink" as packs;
import "portauthor_pixels.ink" as px;
import "portauthor_space.ink" as g;

fn nested(base:j.Json,changes:j.Json,key:String)->j.Json {
    let patch=d.get(changes,key);
    let next=d.overlay(base,d.fields(changes));
    if !d.object(patch) {return next;}
    let merged=d.overlay(d.get(base,key),d.fields(patch));
    return d.overlay(next,[d.member(key,merged)]);
}
// None represents an omitted argument. A JSON null remains an explicit override.
pub fn override(base:Option<j.Json>,changes:Option<j.Json>)->Result<Option<j.Json>,String> {
    if changes.fold(fn(v)=>false,fn(unit)=>true) {return Ok(base);}
    let prior=base.fold(fn(v)=>v,fn(unit)=>j.null());
    let patch=changes.fold(fn(v)=>v,fn(unit)=>j.null());
    if a.string(patch) || patch==j.boolean(false) || base.fold(fn(v)=>v==j.boolean(false),fn(unit)=>true) {return Ok(changes);}
    if !d.object(patch) {return Err("Expected a look binding override");}
    let before=if a.string(prior) {j.object([d.member("asset",prior)])} else {prior};
    if d.has(patch,"asset") && (!d.has(before,"asset") || d.get(patch,"asset")!=d.get(before,"asset")) {return Ok(changes);}
    let next=nested(before,patch,"params");
    let inputs=d.get(patch,"inputs");
    if !d.object(inputs) {return Ok(Some(next));}
    let merged=nested(d.get(before,"inputs"),inputs,"params");
    return Ok(Some(d.overlay(next,[d.member("inputs",merged)])));
}

record Fit {center:List<f64>,scale:f64,}
fn fit(points:List<List<f64>>,size:Option<f64>)->Fit {
    var lo:List<f64>=[1e9f64,1e9f64,1e9f64];
    var hi:List<f64>=[-1e9f64,-1e9f64,-1e9f64];
    for point in points {
        lo=lo.map_indexed(fn(i)=>fn(v)=>math.min(v,point.at_or(i,0f64)));
        hi=hi.map_indexed(fn(i)=>fn(v)=>math.max(v,point.at_or(i,0f64)));
    }
    let delta=g.sub(hi,lo);
    var span:f64=1e-9f64;
    for width in delta {span=math.max(width,span);}
    let longest=span;
    let mid=g.scale(g.add(lo,hi),0.5f64);
    return Fit{center:[mid.at_or(0,0f64),lo.at_or(1,0f64),mid.at_or(2,0f64)],scale:size.fold(fn(n)=>n/longest,fn(unit)=>1f64)};
}
fn num(v:f64)->j.Json {return if is_finite(v) {j.number(if v==0f64 {"0"} else {d.token(v)})} else {j.null()};}
fn mapped(point:List<f64>,frame:Fit,vertex:Bool)->List<j.Json> {
    let scaled=g.scale(g.sub(point,frame.center),frame.scale);
    return scaled.map(fn(v)=>num(px.rounded(if vertex {math.fround(v)} else {v})));
}
fn socket(pair:j.Member,frame:Fit)->j.Member {
    let point=f.vector(pair.value,"p");
    let pos=if length(point)==3 {j.array(mapped(point,frame,false))} else {j.null()};
    return d.member(pair.key,j.object([d.member("p",pos),d.member("dir",d.get(pair.value,"dir"))]));
}
fn color(mesh:j.Json,i:u32,face:List<f64>,values:List<f64>)->List<f64> {
    if d.has(mesh,"vcol") {
        var tint:List<f64>=[0f64,0f64,0f64];
        let missing=d.number(j.null());
        for index in face {
            let start=3*assets.word(index);
            tint=tint.map_indexed(fn(k)=>fn(v)=>v+values.at_or(start+k,missing)/3f64);
        }
        return tint.map(fn(x)=>px.quantize(x));
    }
    let material=assets.word(f.vector(mesh,"tmat").at_or(i,0f64));
    let row=f.values(mesh,"mats").at_or(material,j.null());
    let rgb=if d.has(row,"rgb") {f.vector(row,"rgb")} else {[0.7f64,0.7f64,0.7f64]};
    return rgb.map(fn(x)=>px.quantize(x));
}
fn nearest(colors:List<List<f64>>,tint:List<f64>)->u32 {
    var distance:f64=10f64;
    var best:u32=0;
    var i:u32=0;
    for candidate in colors {
        let next=if candidate==tint {0f64} else {g.dist(candidate,tint)};
        if next<distance {distance=next;best=i;}
        i=i+1;
    }
    return best;
}
record Palette {colors:List<List<f64>>,faces:List<j.Json>,}
fn palette(mesh:j.Json,tri:List<f64>)->Palette {
    let values=f.vector(mesh,"vcol");
    var colors:List<List<f64>>=[];
    var faces:Buffer<j.Json>=Buffer.empty();
    var i:u32=0;
    for face in assets.points(tri) {
        let tint=color(mesh,i,face,values);
        let index=nearest(colors,tint);
        if length(colors)<64 && colors.at_or(index,[])!=tint {
            faces=faces.push(num(f64_from_u32(length(colors))));
            colors=colors.concat([tint]);
        } else {faces=faces.push(num(f64_from_u32(index)));}
        i=i+1;
    }
    return Palette{colors:colors,faces:faces.freeze()};
}
pub fn recipe(mesh:j.Json,size:Option<f64>)->d.View {
    if size.fold(fn(v)=>!is_finite(v) || v<0.05f64 || v>3f64,fn(unit)=>false) {return f.fail("Asset mesh size must be between 0.05 and 3");}
    let pos=f.vector(mesh,"pos");
    let tri=f.vector(mesh,"tri");
    if length(pos)>9216 || length(tri)>9216 {return f.fail("Mesh exceeds the asset triangle budget");}
    if length(pos.filter(fn(v)=>!is_finite(v)))>0 {return f.fail("Mesh coordinates must be finite");}
    if rem_or(length(pos),3,0)!=0 || rem_or(length(tri),3,0)!=0 {return f.fail("Invalid triangle mesh or mesh exceeds the asset budget");}
    let points=assets.points(pos.map(fn(x)=>math.fround(x)));
    let frame=fit(points,size);
    var vertices:Buffer<j.Json>=Buffer.empty();
    for point in points {
        for v in mapped(point,frame,true) {vertices=vertices.push(v);}
    }
    let colors=palette(mesh,tri);
    let rows=colors.colors.map(fn(rgb)=>j.array(rgb.map(fn(v)=>num(v))));
    let result=j.object([d.member("type",j.text("triangle-mesh")),d.member("positions",j.array(vertices.freeze())),d.member("triangles",d.get(mesh,"tri")),
        d.member("colors",j.array(rows)),d.member("faceColors",j.array(colors.faces))]);
    if !d.object(d.get(mesh,"sockets")) {return assets.validateMesh(result);}
    let sockets=j.object(d.fields(d.get(mesh,"sockets")).map(fn(pair)=>socket(pair,frame)));
    return assets.validateMesh(d.overlay(result,[d.member("sockets",sockets)]));
}

// A mesh replacement is a family revision. Preserve variant IDs, weights
// and the active scene selection when installing the updated pack.
pub fn replaceMesh(editor:d.Editor,base:List<j.Json>,packId:String,familyId:String,variant:String,mesh:j.Json,size:Option<f64>)->d.Editor {
    let pack=f.find(edits.installed(editor),packId);
    let family=f.find(f.values(pack,"families"),familyId);
    let rows=f.values(family,"variants");
    let before=f.find(rows,variant);
    if before==j.null() {return d.Editor{..editor,error:string_concat("Unknown variant ",string_concat(variant,string_concat(" in ",familyId)))};}
    let value=recipe(mesh,size);
    if value.error!="" {return d.Editor{..editor,error:value.error};}
    let updated=d.overlay(before,[d.member("recipe",value.snapshot)]);
    let patch=j.object([d.member("variants",j.array(packs.replace(rows,updated)))]);
    let next=edits.reviseFamily(pack,familyId,patch);
    if next.error!="" {return d.Editor{..editor,error:next.error};}
    let enabled=f.strings(d.get(d.get(editor.current,"environment"),"assetPacks"));
    return edits.install(editor,base,next.snapshot,enabled);
}

// Bind palette packs at use time. The scene keeps its authored reference,
// so exporting the scene does not replace a link with resolved colors.
fn policy(row:j.Json,entry:j.Json)->d.View {
    let strength=if d.has(row,"strength") {d.get(row,"strength")} else {j.number("1")};
    let params=props.mapAt(row,"params");
    let colors=d.get(row,"palette");
    if !(d.number(strength)>=0f64 && d.number(strength)<=1f64) || !d.object(params) ||
        (d.has(row,"palette") && colors!=j.boolean(false) && !a.array(colors)) {
        return f.fail("Look overrides need strength in [0, 1], a palette swatch list or false, and named parameters");
    }
    let keys=props.keys(params);
    if length(keys)>0 {return f.fail(string_concat("Unknown look parameter: ",keys.at_or(0,"")));}
    let look=d.get(entry,"look");
    let result=j.object([d.member("id",d.get(look,"id")),d.member("revision",d.get(entry,"revision")),d.member("strength",strength)]);
    if colors==j.boolean(false) {return f.ok(result);}
    let palette=d.get(look,"palette");
    return f.ok(links.field(result,"palette",if d.has(row,"palette") {links.field(palette,"palette",colors)} else {palette}));
}
pub fn bind(binding:Option<j.Json>,catalog:cat.Catalog)->d.View {
    let value=binding.fold(fn(v)=>v,fn(unit)=>j.boolean(false));
    if value==j.boolean(false) {return f.ok(j.null());}
    let row=if a.string(value) {j.object([d.member("asset",value)])} else {value};
    let id=d.text(row,"asset");
    if !a.only(row,["asset","revision","strength","palette","params"]) || !media.owned(id,None) ||
        (d.has(row,"revision") && !packages.revision(f.number(row,"revision"))) {
        return f.fail("Expected a look asset ID and optional positive pack revision");
    }
    let entry=cat.getLook(catalog,id);
    if entry==j.null() {return f.fail(string_concat("Unknown look asset: ",id));}
    if d.has(row,"revision") && f.number(row,"revision")!=f.number(entry,"revision") {
        let msg=string_concat(string_concat("Look asset ",id)," requires pack revision ");
        let suffix=string_concat(", installed ",d.token(f.number(entry,"revision")));
        return f.fail(string_concat(msg,string_concat(d.token(f.number(row,"revision")),suffix)));
    }
    return policy(row,entry);
}
pub fn scene(look:j.Json,catalog:cat.Catalog)->d.View {
    if d.has(look,"targets") || d.has(look,"optics") || d.has(look,"renderStages") {return f.fail("Staged and targeted looks require a render pipeline");}
    if !d.has(look,"asset") {return f.ok(look);}
    let bound=bind(Some(d.get(look,"asset")),catalog);
    if bound.error!="" {return bound;}
    let inline=links.without(look,"asset");
    let constraints=props.mapAt(inline,"paletteConstraints");
    if constraints==j.boolean(false) {return f.ok(inline);}
    if !d.object(constraints) {return f.fail("Scene palette constraints must be an object or false");}
    if !d.has(bound.snapshot,"palette") || f.number(bound.snapshot,"strength")==0f64 || d.has(constraints,"default") {return f.ok(inline);}
    let fallback=links.field(d.get(bound.snapshot,"palette"),"assetId",d.get(bound.snapshot,"id"));
    return f.ok(links.field(inline,"paletteConstraints",links.field(constraints,"default",fallback)));
}
pub fn setLook(editor:d.Editor,changes:j.Json)->d.Editor {
    let source=links.snapshot(editor);
    let look=props.mapAt(source,"look");
    let prior:Option<j.Json>=if d.has(look,"asset") {Some(d.get(look,"asset"))} else {None};
    let next=override(prior,Some(changes));
    let issue=next.fold(fn(v)=>"",fn(e)=>e);
    if issue!="" {return d.Editor{..editor,error:issue};}
    let value=next.fold(fn(v)=>v,fn(e)=>None).fold(fn(v)=>v,fn(unit)=>j.null());
    let authored=links.field(look,"asset",value);
    let catalog=cat.create([],edits.installed(editor));
    if catalog.error!="" {return d.Editor{..editor,error:catalog.error};}
    let resolved=scene(authored,catalog);
    if resolved.error!="" {return d.Editor{..editor,error:resolved.error};}
    let patch=j.object([d.member("look",authored)]);
    return links.commit(editor,links.Plan{patch:patch,report:j.null(),error:""},"Change scene look");
}
