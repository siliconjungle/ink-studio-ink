module StudioAuthorAssets;
import "std:json" as j;
import "portauthor_pixels.ink" as p;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as a;
import "portauthor_records.ink" as r;
import "portauthor_selection.ink" as trim;

fn numbers(raw:j.Json)->List<f64> {return a.items(raw).map(fn(value)=>d.number(value));}
fn num(row:j.Json,key:String,base:f64)->f64 {return if d.has(row,key) {d.number(d.get(row,key))} else {base};}
fn word(n:f64)->u32 {return u32_from_f64(n).fold(fn(v)=>v,fn(unit)=>0);}
fn char64(c:u32)->u32 {
    if c>=65 && c<=90 {return c-65;}
    if c>=97 && c<=122 {return c-71;}
    if c>=48 && c<=57 {return c+4;}
    return if c==43 {62} else {if c==47 {63} else {64}};
}
// Check the actual alphabet, padding and decoded byte count without
// decoding the full image into another array.
fn encoded(text:String,n:u32)->Bool {
    let size=string_byte_len(text);
    let pad=rem_or(3-rem_or(n,3,0),3,0);
    if size!=4*quot_or(n+2,3,0) || size<pad {return false;}
    return repeat_until(size,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>
        if i<size-pad {char64(r.byteAt(text,i))<64} else {r.byteAt(text,i)==61});
}
fn bytes(row:j.Json,field:String,n:u32)->Bool {
    return a.string(d.get(row,field)) && encoded(d.text(row,field),n);
}
fn optional(row:j.Json,field:String,n:u32)->Bool {return !d.has(row,field) || bytes(row,field,n);}
fn imageSize(image:j.Json)->u32 {
    let w=d.number(d.get(image,"width"));
    let h=d.number(d.get(image,"height"));
    if !p.integer(w,1f64,128f64) || !p.integer(h,1f64,128f64) {return 0;}
    let n=word(w)*word(h);
    return if bytes(image,"rgb",3*n) && optional(image,"alpha",n) {n} else {0};
}
fn sampler(map:j.Json,channel:String,count:u32)->Bool {
    if channel=="color" {
        let mode=if d.has(map,"alphaMode") {d.text(map,"alphaMode")} else {"OPAQUE"};
        if !p.alpha(mode,num(map,"alphaCutoff",0.5f64),num(map,"opacity",1f64)) {return false;}
    }
    let low=if channel=="normal" {-16f64} else {0f64};
    let high=if channel=="normal" || channel=="emission" {16f64} else {1f64};
    if !p.vector(numbers(d.get(map,"factor")),3f64,low,high) {return false;}
    if !d.has(map,"image") && channel!="normal" {return true;}
    let wrap=a.items(d.get(map,"wrap")).map(fn(v)=>j.as_text(v).fold(fn(s)=>s,fn(e)=>""));
    return length(wrap)==2 && p.sampler(d.number(d.get(map,"image")),f64_from_u32(count),wrap.at_or(0,""),wrap.at_or(1,""),d.text(map,"filter"));
}
fn layer(row:j.Json,channel:String,images:u32,vertices:u32,faces:u32)->String {
    let maps=d.get(row,"maps");
    let entries=a.items(maps);
    let bindings=d.get(row,"faces");
    let uv=d.get(row,"uv");
    let error=string_concat("Invalid asset ",channel);
    let normal=optional(row,"normals",vertices*3) && (!d.has(row,"tangents") || (d.text(row,"normals")!="" && bytes(row,"tangents",vertices*4)));
    if !a.array(uv) || !p.vector(numbers(uv),2f64*f64_from_u32(vertices),-1e6f64,1e6f64) ||
        !a.array(maps) || length(entries)>16 || !a.array(bindings) ||
        !p.indices(numbers(bindings),f64_from_u32(faces),-1f64,f64_from_u32(length(entries))-1f64) ||
        (channel=="normal" && !normal) {return string_concat(error," texture");}
    if length(entries.filter(fn(v)=>!sampler(v,channel,images)))>0 {return string_concat(error," sampler");}
    return "";
}
pub fn validateTexture(texture:j.Json,vertices:u32,faces:u32)->String {
    let images=d.get(texture,"images");
    let rows=a.items(images);
    let layers=if d.has(texture,"layers") {d.get(texture,"layers")} else {j.object([])};
    if !optional(texture,"alphaTints",vertices) || !optional(texture,"tints",vertices*3) ||
        !a.array(images) || length(rows)>16 || !a.only(layers,["normal","roughness","emission"]) {return "Invalid asset texture";}
    let sizes=rows.map(fn(image)=>imageSize(image));
    if length(sizes.filter(fn(n)=>n==0))>0 {return "Invalid asset texture image";}
    let pixels:u32=foldl(sizes,0,fn(n)=>fn(total)=>total+n);
    if pixels>16384 {return "Asset images exceed the texel budget";}
    var error:String=layer(texture,"color",length(rows),vertices,faces);
    for pair in d.fields(layers) {
        if error=="" {error=layer(pair.value,pair.key,length(rows),vertices,faces);}
    }
    return error;
}
fn socket(pair:j.Member)->Bool {
    return r.named(pair.key) && trim.bounds(pair.key).units<=80 &&
        p.socket(numbers(d.get(pair.value,"p")),numbers(d.get(pair.value,"dir")));
}
fn points(data:List<f64>)->List<List<f64>> {
    let rows:Buffer<List<f64>>=Buffer.empty();
    let result=repeat_until(quot_or(length(data),3,0),rows,fn(out)=>false,fn(i)=>fn(out)=>
        out.push([data.at_or(3*i,0f64),data.at_or(3*i+1,0f64),data.at_or(3*i+2,0f64)]));
    return result.freeze();
}
pub fn validateMesh(mesh:j.Json)->d.View {
    let pos=numbers(d.get(mesh,"positions"));
    let tri=numbers(d.get(mesh,"triangles"));
    let vertices=quot_or(length(pos),3,0);
    let faces=quot_or(length(tri),3,0);
    if d.text(mesh,"type")!="triangle-mesh" || !p.geometry(pos,tri,f64_from_u32(vertices),f64_from_u32(faces)) {
        return d.View{snapshot:j.null(),error:"Invalid triangle mesh or mesh exceeds the asset budget"};
    }
    let colors=a.items(d.get(mesh,"colors")).map(fn(v)=>numbers(v));
    if !p.colors(colors,numbers(d.get(mesh,"faceColors")),f64_from_u32(faces)) {return d.View{snapshot:j.null(),error:"Invalid mesh face colors"};}
    let sockets=d.get(mesh,"sockets");
    if d.has(mesh,"sockets") && (!d.object(sockets) || length(d.fields(sockets))>32 || length(d.fields(sockets).filter(fn(q)=>!socket(q)))>0) {
        return d.View{snapshot:j.null(),error:"Invalid mesh socket"};
    }
    if !p.area(points(pos),tri.map(fn(n)=>word(n))) {return d.View{snapshot:j.null(),error:"Mesh surface area is outside the asset budget"};}
    let error=if d.has(mesh,"texture") {validateTexture(d.get(mesh,"texture"),vertices,faces)} else {""};
    return d.View{snapshot:if error=="" {mesh} else {j.null()},error:error};
}

record Embedded {mime:String,pixels:List<u32>,error:String,}
fn bad(reason:String)->Embedded {return Embedded{mime:"",pixels:[],error:reason};}
fn slice(text:String,start:u32,end:u32)->String {return string_slice(text,start,end).fold(fn(v)=>v,fn(unit)=>"");}
fn octet(text:String,i:u32)->u32 {
    let k=rem_or(i,3,0);
    let offset=4*quot_or(i,3,0)+k;
    let left=char64(r.byteAt(text,offset));
    let right=char64(r.byteAt(text,offset+1));
    if k==0 {return left*4+quot_or(right,16,0);}
    if k==1 {return rem_or(left,16,0)*16+quot_or(right,4,0);}
    return rem_or(left,4,0)*64+right;
}
fn dataUri(uri:String)->Embedded {
    let invalid=bad("GLB base-color images must be embedded");
    let png=slice(uri,0,22)=="data:image/png;base64,";
    if !png && slice(uri,0,23)!="data:image/jpeg;base64," {return invalid;}
    let text=slice(uri,if png {22} else {23},string_byte_len(uri));
    let n=string_byte_len(text);
    if n<2 {return invalid;}
    let pad:u32=if r.byteAt(text,n-1)==61 {if r.byteAt(text,n-2)==61 {2} else {1}} else {0};
    let count=n-pad;
    let size=quot_or(count*3,4,0);
    if count==0 || rem_or(count,4,0)==1 || (pad>0 && rem_or(n,4,0)!=0) ||
        !repeat_until(count,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>char64(r.byteAt(text,i))<64) {return invalid;}
    let buffer:Buffer<u32>=Buffer.empty();
    let result=repeat_until(size,buffer,fn(b)=>false,fn(i)=>fn(b)=>b.push(octet(text,i)));
    return Embedded{mime:if png {"image/png"} else {"image/jpeg"},pixels:result.freeze(),error:""};
}
pub fn embeddedImage(document:j.Json,bin:List<u32>,index:u32)->Embedded {
    let image=a.items(d.get(document,"images")).at_or(index,j.null());
    if a.string(d.get(image,"uri")) {
        if d.has(image,"bufferView") {return bad("GLB base-color images must be embedded");}
        return dataUri(d.text(image,"uri"));
    }
    let mime=d.text(image,"mimeType");
    let views=a.items(d.get(document,"bufferViews"));
    let id=d.number(d.get(image,"bufferView"));
    let row=views.at_or(word(id),j.null());
    let start=if d.get(row,"byteOffset")==j.null() {0f64} else {d.number(d.get(row,"byteOffset"))};
    let size=d.number(d.get(row,"byteLength"));
    if !p.integer(id,0f64,f64_from_u32(length(views))-1f64) ||
        !p.embedded(mime,d.number(d.get(row,"buffer")),start,size,f64_from_u32(length(bin))) {
        return bad("GLB base color needs an embedded PNG or JPEG image");
    }
    return Embedded{mime:mime,pixels:bin.drop(word(start)).take(word(size)),error:""};
}
