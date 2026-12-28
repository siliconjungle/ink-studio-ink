module Studio.SceneRaster;

import "rig.ink" as r;
import "scene_mesh.ink" as mesh;
import "scene_shapes.ink" as shapes;
import "geometry_mesh.ink" as geo;
import "geometry_math.ink" as math;
import "geometry_profile.ink" as profile;
import "geometry_interchange.ink" as io;
import "geometry_spatial.ink" as space;
import "portscene_core.ink" as graph;
import "portscene_sdf.ink" as sdf;
import "portscene_volume.ink" as volume;
import "portfield_raster.ink" as raster;
import "portauthor_records.ink" as records;

// par-geometry-sdf.js, par-geometry-raster.js and paq-raster-core.js.
// Raw channels remain numeric through thresholding; only display colors
// pass through straight-alpha byte conversion.
record Image {width:u32,height:u32,channels:u32,data:List<f64>,}
record Layout {step:r.Point,center:r.Point,axis:String,objects:List<String>,materials:List<String>,}
record Slices {value:List<Image>,objectId:List<Image>,materialId:List<Image>,layout:Layout,}
record SliceOptions {width:u32,height:u32,count:u32,axis:String,level:f64,color:r.Point,}
pub fn defaults()->SliceOptions {
    return SliceOptions{width:32,height:32,count:20,axis:"z",level:0f64,color:mesh.tint()};
}
fn axis(name:String)->Bool {return name=="x"||name=="y"||name=="z";}
fn ids(v:List<u32>,o:SliceOptions)->Image {
    return Image{width:o.width,height:o.height,channels:1,data:v.map(fn(i)=>f64_from_u32(i))};
}
fn sample(f:shapes.Field,palette:List<graph.Swatch>,o:SliceOptions,g:graph.SliceGrid,layout:Layout)->Result<Slices,String> {
    var pixels:Buffer<Image>=Buffer.empty();
    var owners:Buffer<Image>=Buffer.empty();
    var paints:Buffer<Image>=Buffer.empty();
    var valid:Bool=true;
    for i in profile.indices(o.count) {
        let batch=graph.sliceBatch(f.plan,g,0,o.width*o.height,f64_from_u32(i),o.level,palette,o.color,layout.objects,layout.materials);
        valid=valid&&batch.valid;
        pixels=pixels.push(Image{width:o.width,height:o.height,channels:4,data:batch.data});
        owners=owners.push(ids(batch.owners,o));
        paints=paints.push(ids(batch.paints,o));
    }
    if !valid {return Err("Signed distance sample must be finite");}
    return Ok(Slices{value:pixels.freeze(),objectId:owners.freeze(),materialId:paints.freeze(),layout:layout});
}
pub fn sdfSlices(f:shapes.Field,palette:List<graph.Swatch>,o:SliceOptions)->Result<Slices,String> {
    if o.width==0||o.height==0||o.width>4096||o.height>4096||o.width*o.height>131072 {
        return Err("3D graph image exceeds its pixel budget");
    }
    if o.count<1||o.count>256||o.width*o.height*o.count>131072||!axis(o.axis)||!is_finite(o.level) {
        return Err("Invalid signed-field slice count, axis or level");
    }
    if !shapes.domain(f.bounds) {return Err("Expected finite increasing XYZ bounds");}
    if !mesh.color(o.color) {return Err("Expected an RGB color in #rrggbb or normalized channels");}
    if o.width*o.height*o.count>quot_or(120000000,f.plan.work,0) {return Err("Signed field exceeds its sampling work budget");}
    let g=graph.sliceGrid(f.bounds.min,f.bounds.max,o.width,o.height,o.count,o.axis);
    let layout=Layout{step:g.step,center:g.origin,axis:o.axis,objects:catalog(f.plan.objects),
        materials:catalog(f.plan.materials)};
    return sample(f,palette,o,g,layout);
}
record Options {step:r.Point,center:r.Point,axis:String,threshold:u32,channel:String,index:Option<u32>,edge:Option<r.Point>,front:Bool,}
pub fn options()->Options {
    return Options{step:r.point(0.05f64,0.05f64,0.05f64),center:r.zero(),axis:"z",threshold:128,
        channel:"alpha",index:None,edge:None,front:false};
}
pub fn aligned(layout:Layout)->Options {
    return Options{..options(),step:layout.step,axis:layout.axis,center:layout.center};
}
record Report {solid:u32,slices:u32,vertices:u32,triangles:u32,axis:String,}
record Product {value:mesh.Mesh,front:Option<mesh.Mesh>,bounds:space.Box,report:Report,}
record Pixels {rgba:List<u32>,mask:List<u32>,}
fn size(x:f64)->Bool {return x>=1e-5f64&&x<=1e3f64;}
fn valid(img:Image,w:u32,h:u32)->Bool {
    return img.width==w&&img.height==h&&img.channels>=1&&img.channels<=4&&length(img.data)==w*h*img.channels&&
        foldl(img.data,true,fn(n)=>fn(ok)=>ok&&is_finite(n));
}
fn allowed(img:Image,o:Options)->Bool {
    let k=o.channel;
    return o.index.fold(fn(i)=>i<img.channels,fn(unit)=>k=="r"||k=="g"||k=="b"||k=="alpha"||k=="luma");
}
fn byte(v:f64)->u32 {return math.unsigned(raster.byte(v));}
fn selected(o:Options,img:Image,j:u32,c:r.Point,a:f64)->f64 {
    if o.index!=None {return img.data.at_or(j+o.index.fold(fn(i)=>i,fn(unit)=>0),0f64);}
    if o.channel=="alpha" {return a;}
    if o.channel=="luma" {return if img.channels<3 {c.x} else {raster.luma(c.x,c.y,c.z)};}
    return if o.channel=="r" {c.x} else {if o.channel=="g" {c.y} else {c.z}};
}
fn pixels(img:Image,o:Options)->Pixels {
    var data:Buffer<u32>=Buffer.empty();
    var mask:Buffer<u32>=Buffer.empty();
    for i in profile.indices(img.width*img.height) {
        let j=i*img.channels;
        let x=img.data.at_or(j,0f64);
        let c=if img.channels<3 {r.point(x,x,x)} else {r.point(x,img.data.at_or(j+1,0f64),img.data.at_or(j+2,0f64))};
        let a=if img.channels==2||img.channels==4 {img.data.at_or(j+img.channels-1,0f64)} else {255f64};
        data=data.push(byte(c.x)).push(byte(c.y)).push(byte(c.z)).push(byte(255f64*raster.alpha(a)));
        mask=mask.push(if selected(o,img,j,c,a)>=f64_from_u32(o.threshold) {255} else {0});
    }
    return Pixels{rgba:data.freeze(),mask:mask.freeze()};
}
fn material(rgb:r.Point)->io.Material {
    let c=volume.bytes(rgb);
    let tail=string_concat(mesh.text(c.y),string_concat(",",mesh.text(c.z)));
    let name=string_concat("cell-",string_concat(mesh.text(c.x),string_concat(",",tail)));
    return io.Material{name:name,rgb:rgb};
}
fn convert(raw:volume.Mesh,mats:List<io.Material>)->mesh.Mesh {
    var uv:Buffer<f64>=Buffer.empty();
    for v in raw.vertices {uv=uv.push(v.u).push(v.v);}
    let pos=mesh.flatten(raw.vertices.map(fn(v)=>v.p));
    return mesh.Mesh{pos:geo.make(pos),tri:raw.indices,tmat:raw.materials,mats:mats,uvs:geo.make(uv.freeze()),normals:[],vcol:[]};
}
fn build(g:volume.Grid)->Result<Product,String> {
    let raw=volume.build(g);
    if raw.error!="" {return Err(raw.error);}
    let mats=raw.colors.map(fn(c)=>material(c));
    let report=Report{solid:raw.solid,slices:g.depth,vertices:length(raw.value.vertices),
        triangles:quot_or(length(raw.value.indices),3,0),axis:g.axis};
    let front:Option<mesh.Mesh>=if g.front {Some(convert(raw.front,mats))} else {None};
    return Ok(Product{value:convert(raw.value,mats),front:front,bounds:space.Box{min:raw.lo,max:raw.hi},report:report});
}
pub fn sliceStack(images:List<Image>,o:Options)->Result<Product,String> {
    let first=images.at_or(0,Image{width:0,height:0,channels:0,data:[]});
    let w=first.width;
    let h=first.height;
    let n=length(images);
    if n==0||n>256||w==0||h==0||w>1024||h>1024||w*h*n>131072||!axis(o.axis)||!mesh.vector(o.center)||
        !size(o.step.x)||!size(o.step.y)||!size(o.step.z)||o.threshold<1||o.threshold>255||
        !foldl(images,true,fn(img)=>fn(ok)=>ok&&valid(img,w,h)) {
        return Err("Slice mesh needs aligned rasters within its voxel budget, positive spacing and a valid axis");
    }
    if !foldl(images,true,fn(img)=>fn(ok)=>ok&&allowed(img,o)) {
        return Err(string_concat("Unknown or unavailable raster channel ",o.index.fold(fn(i)=>mesh.text(f64_from_u32(i)),fn(unit)=>o.channel)));
    }
    let edge=o.edge.fold(fn(c)=>c,fn(unit)=>r.zero());
    if !mesh.color(edge) {return Err("Expected an RGB color in #rrggbb or normalized channels");}
    let layers=images.map(fn(img)=>pixels(img,o));
    return build(volume.Grid{width:w,height:h,depth:n,threshold:o.threshold,mask:layers.map(fn(l)=>l.mask),rgba:layers.map(fn(l)=>l.rgba),
        spacing:o.step,center:o.center,axis:o.axis,edge:edge,tinted:o.edge!=None,front:o.front});
}
pub fn extrudeImage(img:Image,depth:f64,o:Options)->Result<Product,String> {
    return sliceStack([img],Options{..o,step:r.point(o.step.x,o.step.y,depth),axis:"z",front:true});
}

// UTF-8 is already scalar-ordered. Move U+E000..FFFF (leading EE/EF)
// behind the supplementary planes to recover JS UTF-16 lexical order.
fn key(s:String)->List<u32> {
    return profile.indices(string_byte_len(s)).map(fn(i)=>rank(shapes.byte(s,i)));
}
fn rank(byte:u32)->u32 {return if byte==238||byte==239 {byte+32} else {byte};}
fn catalog(names:List<String>)->List<String> {
    let order=records.orderedKeys(names.map(fn(s)=>key(s)));
    return sdf.catalog(order.map(fn(i)=>names.at_or(i,"")),"");
}
