module Studio.SceneMeshes;
import "scene_mesh.ink" as mesh;
import "geometry_mesh.ink" as geo;
import "geometry_profile.ink" as profile;
import "geometry_interchange.ink" as io;
import "geometry_math.ink" as math;
import "portmesh_core.ink" as core;
import "sprite_surface.ink" as sprite;
import "rig.ink" as r;
import "scene_shapes.ink" as shapes;
import "scene_layers.ink" as layersApi;

// scene-meshes.js. Materials are in source slot order, regions are
// shelf-packed in descending height order, vertices in material draw order.
// Top-down source words are RRGGBBAA. The shared sprite atlas stores
// ABGR words (RGBA bytes in memory). Empty pixels denote a solid tint.
record Material {id:String,color:u32,width:u32,height:u32,pixels:List<u32>,alphaCutoff:f64,}
pub fn solid(id:String,color:u32)->Material {
    return Material{id:id,color:color,width:1,height:1,pixels:[],alphaCutoff:0.5f64};
}
record Settings {
    lighting:String,emissiveGain:f64,alphaMode:String,alphaCutoff:f64,
    sidedness:String,minFilter:String,magFilter:String,
}
pub fn defaults()->Settings {
    return Settings{lighting:"lit",emissiveGain:0f64,alphaMode:"mask",alphaCutoff:0.5f64,sidedness:"double",
        minFilter:"nearest",magFilter:"nearest"};
}
fn filterMode(mode:String)->Bool {return mode=="nearest"||mode=="linear";}
fn validSettings(a:Settings)->Bool {
    return (a.lighting=="lit"||a.lighting=="unlit") && a.emissiveGain>=0f64 && a.emissiveGain<=64f64 &&
        (a.alphaMode=="mask"||a.alphaMode=="opaque"||a.alphaMode=="blend") && unit(a.alphaCutoff) &&
        (a.sidedness=="front"||a.sidedness=="double") && filterMode(a.minFilter) && filterMode(a.magFilter);
}
record Layout {set:u32,uvs:List<f64>,}
record Input {
    id:String,objectId:String,partId:Option<String>,source:mesh.Mesh,materials:List<Material>,
    layouts:List<Layout>,bindings:List<io.Binding>,settings:List<Option<Settings>>,faces:List<String>,
}
pub fn input(id:String,source:mesh.Mesh,materials:List<Material>)->Input {
    return Input{id:id,objectId:id,partId:None,source:source,materials:materials,layouts:[],bindings:[],settings:[],faces:[]};
}
record Layer {surface:sprite.Mesh,cornerNormals:List<f64>,groups:List<core.DrawGroup>,regions:List<sprite.Rect>,
    sceneMeshId:String,objectId:String,partId:Option<String>,tileWraps:List<Range>,settings:List<Option<Settings>>,featureFaces:List<String>,}
record SceneMesh {
    id:String,objectId:String,partId:Option<String>,vertices:u32,triangles:u32,
    rest:List<f64>,positions:List<f64>,indices:List<u32>,normals:List<f64>,
    materials:List<String>,slots:List<u32>,layouts:List<Layout>,bindings:List<io.Binding>,
    draw:List<u32>,sourceToDraw:List<u32>,drawIndices:List<u32>,layer:Layer,state:core.PoseState,
}
fn byte(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(n)=>n,fn(u)=>0);}
fn name(s:String)->Bool {
    return repeat_until(string_byte_len(s),false,fn(ok)=>ok,fn(i)=>fn(ok)=>
        (byte(s,i)<128 || byte(s,i)>=192) && !shapes.whitespace(s,i));
}
fn mask(s:String)->Bool {
    let n=string_byte_len(s);
    if n<6 || n>69 || byte(s,0)!=109 || byte(s,1)!=97 || byte(s,2)!=115 || byte(s,3)!=107 || byte(s,4)!=47 {return false;}
    return repeat_until(n-5,true,fn(ok)=>!ok,fn(i)=>fn(ok)=>letter(byte(s,i+5),i>0));
}
fn letter(x:u32,tail:Bool)->Bool {return x>=97 && x<=122 || x>=48 && x<=57 || tail&&(x==45||x==95);}
fn resolve(rows:List<io.Binding>,channel:String)->u32 {
    if mask(channel) {return io.find(rows,channel,io.resolveUV(rows,"masks"));}
    return io.resolveUV(rows,channel);
}
fn coords(layouts:List<Layout>,id:u32)->List<f64> {
    let empty:List<f64>=[];
    return foldl(layouts,empty,fn(l)=>fn(prev)=>if l.set==id {l.uvs} else {prev});
}
fn unit(x:f64)->Bool {return x>=0f64 && x<=1f64;}
fn validUV(data:List<f64>,n:u32)->Bool {
    return length(data)==2*n && foldl(data,true,fn(x)=>fn(ok)=>ok&&unit(x));
}
fn charts(a:Input,n:u32)->Result<List<Layout>,String> {
    if !validUV(a.source.uvs,n) {return Err("Expected normalized UV pairs");}
    var rows:List<Layout>=[Layout{set:0,uvs:geo.make(a.source.uvs)}];
    var valid:Bool=true;
    for l in a.layouts {
        valid=valid && l.set>0 && l.set<=31 && length(coords(rows,l.set))==0 && validUV(l.uvs,n);
        rows=rows.concat([Layout{set:l.set,uvs:geo.make(l.uvs)}]);
    }
    for b in a.bindings {
        valid=valid && io.binding(b.name,mask(b.name)) && length(coords(rows,b.layout))>0;
    }
    if !valid {return Err("Invalid UV set or binding");}
    return Ok(rows);
}
fn allFinite(values:List<f64>)->Bool {return foldl(values,true,fn(v)=>fn(ok)=>ok&&is_finite(v));}
fn positionsOf(values:List<f64>,count:u32)->Result<List<f64>,String> {
    if length(values)!=count || !core.positionCount(f64_from_u32(count)) {return Err("Expected XYZ positions");}
    let pos=geo.make(values);
    if !allFinite(pos) {return Err("Positions exceed float storage");}
    return Ok(pos);
}
fn normalRows(data:List<f64>,count:u32)->Result<List<f64>,String> {
    if length(data)==0 {return Ok([]);}
    if length(data)!=count || !allFinite(data) {return Err("Expected finite normals");}
    let rows=mesh.triples(data);
    if !foldl(rows,true,fn(p)=>fn(ok)=>ok&&is_finite(math.len(p))) {return Err("Normals exceed direction budget");}
    return Ok(geo.make(mesh.flatten(rows.map(fn(p)=>core.normal(p)))));
}
fn validMaterial(m:Material)->Bool {
    return name(m.id)&&m.color<=16777215&&unit(m.alphaCutoff)&&m.width>0&&m.width<=2048&&m.height>0&&m.height<=2048 &&
        (length(m.pixels)==m.width*m.height || length(m.pixels)==0&&m.width==1&&m.height==1);
}
fn unique(names:List<String>)->Bool {
    var seen:List<String>=[];
    var ok:Bool=true;
    for id in names {
        ok=ok && !foldl(seen,false,fn(k)=>fn(found)=>found||k==id);
        seen=seen.concat([id]);
    }
    return ok;
}
fn faces(a:Input,n:u32)->Result<List<u32>,String> {
    let tri=a.source.tri;
    let count=quot_or(length(tri),3,0);
    if count==0 || count>250000 || count*3!=length(tri) || !foldl(tri,true,fn(i)=>fn(ok)=>ok&&i<n) {
        return Err("Expected indexed triangles");
    }
    let k=length(a.materials);
    if k==0 || k>64 || !foldl(a.materials,true,fn(m)=>fn(ok)=>ok&&validMaterial(m)) ||
        !unique(a.materials.map(fn(m)=>m.id)) {return Err("Invalid scene materials");}
    let slots=a.source.tmat;
    if length(slots)==0 && k==1 {return Ok(mesh.zeros(count));}
    if length(slots)!=count || !foldl(slots,true,fn(i)=>fn(ok)=>ok&&i<k) {return Err("Invalid face material");}
    return Ok(slots);
}
record Packing {regions:List<sprite.Rect>,width:u32,height:u32,}
fn pack(plan:core.DrawPlan,materials:List<Material>)->Packing {
    let width=math.unsigned(plan.width);
    var regions:Buffer<sprite.Rect>=buffer_fill(length(materials),sprite.whole(0,0));
    var x:u32=0;
    var y:u32=0;
    var shelf:u32=0;
    for slot in plan.tiles {
        let m=materials.at_or(slot,solid("",0));
        if x+m.width>width {x=0;y=y+shelf;shelf=0;}
        regions=regions.set(slot,sprite.Rect{x:x,y:y,width:m.width,height:m.height});
        x=x+m.width;
        if m.height>shelf {shelf=m.height;}
    }
    return Packing{regions:regions.freeze(),width:width,height:y+shelf};
}
fn rgb(word:u32)->r.Point {
    return r.point(f64_from_u32(wrapping_shr(word,16)&255),f64_from_u32(wrapping_shr(word,8)&255),f64_from_u32(word&255));
}
fn abgr(p:u32)->u32 {
    return (p&255)*16777216+(p&65280)*256+(wrapping_shr(p,8)&65280)+wrapping_shr(p,24);
}
fn paint(m:Material,i:u32,rawAlpha:Bool)->u32 {
    if length(m.pixels)==0 {return m.color*256+255;}
    let p=m.pixels.at_or(i,0);
    let value=core.shadeTexel(rgb(wrapping_shr(p,8)),f64_from_u32(p&255),rgb(m.color),false,false,m.alphaCutoff);
    if rawAlpha {return math.unsigned(value.ink)*256+(p&255);}
    return if value.visible {math.unsigned(value.ink)*256+255} else {0};
}
fn atlas(layout:Packing,materials:List<Material>,settings:List<Option<Settings>>)->sprite.Atlas {
    var pixels:Buffer<u32>=buffer_fill(layout.width*layout.height,0);
    var slot:u32=0;
    for region in layout.regions {
        let m=materials.at_or(slot,solid("",0));
        let raw=settings.at_or(slot,None)!=None;
        for y in profile.indices(region.height) {
            for x in profile.indices(region.width) {
                pixels=pixels.set((region.y+y)*layout.width+region.x+x,abgr(paint(m,y*region.width+x,raw)));
            }
        }
        slot=slot+1;
    }
    let image=sprite.Raster{pixels:pixels.freeze(),width:layout.width,height:layout.height};
    return sprite.Atlas{image:image,history:sprite.fresh()};
}
fn gather(indices:List<u32>,order:List<u32>)->List<u32> {
    var ids:Buffer<u32>=Buffer.empty();
    for face in order {
        let i=face*3;
        ids=ids.push(indices.at_or(i,0)).push(indices.at_or(i+1,0)).push(indices.at_or(i+2,0));
    }
    return ids.freeze();
}
fn drawVertices(pos:List<f64>,uv:List<f64>,indices:List<u32>,plan:core.DrawPlan,regions:List<sprite.Rect>)->List<f32> {
    var words:Buffer<f32>=Buffer.empty();
    for group in plan.groups {
        let region=regions.at_or(group.material,sprite.whole(0,0));
        for i in profile.indices(group.end-group.start) {
            let id=indices.at_or(group.start+i,0);
            let p=mesh.point(pos,id);
            let u=core.atlas(f64_from_u32(region.x),f64_from_u32(region.width),uv.at_or(id*2,0f64));
            let v=core.atlas(f64_from_u32(region.y),f64_from_u32(region.height),uv.at_or(id*2+1,0f64));
            words=words.push(f32_from_f64(p.x)).push(f32_from_f64(p.y)).push(f32_from_f64(p.z)).push(f32_from_f64(u)).push(f32_from_f64(v));
        }
    }
    return words.freeze();
}
fn box(pos:List<f64>)->core.PoseBox {
    let p=mesh.point(pos,0);
    return core.poseBounds(mesh.triples(pos),core.PoseBox{min:p,max:p});
}
fn build(a:Input,pos:List<f64>,slots:List<u32>,layouts:List<Layout>,normals:List<f64>,plan:core.DrawPlan)->Result<SceneMesh,String> {
    let packing=pack(plan,a.materials);
    if packing.height>2048 || plan.area>4194304f64 {return Err("Mesh textures exceed the atlas budget");}
    let ids=gather(a.source.tri,plan.draw);
    let uv=coords(layouts,resolve(a.bindings,"pigment"));
    let vertices=drawVertices(pos,uv,ids,plan,packing.regions);
    let surface=sprite.Mesh{atlas:atlas(packing,a.materials,a.settings),vertices:vertices,normalPixels:[],geometry:sprite.freshGeometry()};
    let corners=if length(normals)==0 {normals} else {mesh.flatten(ids.map(fn(i)=>mesh.point(normals,i)))};
    let layer=Layer{surface:surface,cornerNormals:corners,groups:plan.groups,regions:packing.regions,
        sceneMeshId:a.id,objectId:a.objectId,partId:a.partId,tileWraps:[],settings:a.settings,
        featureFaces:if length(a.faces)==0 {a.faces} else {plan.draw.map(fn(f)=>a.faces.at_or(f,""))}};
    return Ok(SceneMesh{id:a.id,objectId:a.objectId,partId:a.partId,vertices:quot_or(length(pos),3,0),triangles:length(slots),
        rest:pos,positions:pos,indices:a.source.tri,normals:normals,materials:a.materials.map(fn(m)=>m.id),slots:slots,
        layouts:layouts,bindings:a.bindings,draw:plan.draw,sourceToDraw:plan.source,drawIndices:ids,layer:layer,state:core.PoseState{bounds:box(pos),revision:0f64}});
}
pub fn create(a:Input)->Result<SceneMesh,String> {
    if !name(a.id)||!name(a.objectId)||!a.partId.fold(fn(id)=>name(id),fn(u)=>true) {return Err("Expected mesh and object IDs");}
    let count=length(a.source.pos);
    let pos=positionsOf(a.source.pos,count)?;
    let n=quot_or(count,3,0);
    let slots=faces(a,n)?;
    if length(a.faces)!=0 && length(a.faces)!=length(slots) {return Err("Expected source face names");}
    if length(a.settings)!=0 && (length(a.settings)!=length(a.materials) ||
        !foldl(a.settings,true,fn(rule)=>fn(ok)=>ok&&rule.fold(fn(v)=>validSettings(v),fn(u)=>true))) {
        return Err("Invalid tileset settings");
    }
    let layouts=charts(a,n)?;
    let normals=normalRows(a.source.normals,count)?;
    let plan=core.drawPlan(a.materials.map(fn(m)=>core.Tile{width:f64_from_u32(m.width),height:f64_from_u32(m.height),mips:false}),slots);
    return build(a,pos,slots,layouts,normals,plan);
}
pub fn bounds(m:SceneMesh)->core.PoseBox {return m.state.bounds;}
pub fn revision(m:SceneMesh)->f64 {return m.state.revision;}
pub fn layer(m:SceneMesh)->Layer {return m.layer;}
pub fn sourceTriangle(m:SceneMesh,drawTriangle:u32)->Option<u32> {
    if drawTriangle>=m.triangles {return None;}
    return Some(m.draw.at_or(drawTriangle,0));
}
fn size(m:SceneMesh)->r.Point {
    let a=m.layer.surface.atlas.image;
    return r.point(f64_from_u32(m.triangles),f64_from_u32(a.width),f64_from_u32(a.height));
}
pub fn listMeshes(authored:List<SceneMesh>,enabled:Bool,additional:List<SceneMesh>)->Result<List<SceneMesh>,String> {
    if !enabled {return Ok([]);}
    let rows=authored.concat(additional);
    if length(rows)>32 || !unique(rows.map(fn(m)=>m.id)) || !core.sceneSize(rows.map(fn(m)=>size(m))) {
        return Err("Scene meshes need distinct IDs and must fit the scene budgets");
    }
    return Ok(rows);
}
pub fn layers(authored:List<SceneMesh>,enabled:Bool,additional:List<SceneMesh>)->Result<List<Layer>,String> {
    let rows=listMeshes(authored,enabled,additional)?;
    return Ok(rows.map(fn(m)=>layer(m)));
}
record Channel {uvSet:u32,uv:core.UV,}
fn component(data:List<f64>,ids:List<u32>,i:u32,k:u32,w:r.Point)->f64 {
    return core.blend(data.at_or(2*ids.at_or(i,0)+k,0f64),data.at_or(2*ids.at_or(i+1,0)+k,0f64),
        data.at_or(2*ids.at_or(i+2,0)+k,0f64),w);
}
pub fn layoutUV(m:SceneMesh,triangle:u32,w:r.Point,set:u32)->Result<Channel,String> {
    let data=coords(m.layouts,set);
    if length(data)==0 {return Err("Unknown scene UV set");}
    if triangle>=m.triangles || !core.weights(w) {return Err("Expected triangle and barycentric weights");}
    return Ok(Channel{uvSet:set,uv:core.UV{x:component(data,m.indices,3*triangle,0,w),y:component(data,m.indices,3*triangle,1,w)}});
}
pub fn channelUV(m:SceneMesh,triangle:u32,w:r.Point,channel:String)->Result<Channel,String> {
    if !io.binding(channel,mask(channel)) {return Err("Unknown material channel");}
    return layoutUV(m,triangle,w,resolve(m.bindings,channel));
}
record Pigment {color:u32,material:String,}
fn centroid(data:List<f64>,ids:List<u32>,i:u32,k:u32)->f64 {
    return component(data,ids,i,k,r.point(1f64,1f64,1f64))/3f64;
}
pub fn trianglePigment(m:SceneMesh,triangle:u32)->Result<Pigment,String> {
    if triangle>=m.triangles {return Err("Expected a triangle on the mesh");}
    let slot=m.slots.at_or(triangle,0);
    let data=coords(m.layouts,resolve(m.bindings,"pigment"));
    let u=centroid(data,m.indices,triangle*3,0);
    let v=centroid(data,m.indices,triangle*3,1);
    return Ok(Pigment{material:m.materials.at_or(slot,""),color:layersApi.hex(texel(m,triangle,u,v))});
}
pub fn texel(m:SceneMesh,triangle:u32,u:f64,v:f64)->u32 {
    let slot=m.slots.at_or(triangle,0);
    let region=m.layer.regions.at_or(slot,sprite.whole(0,0));
    let wrap=wrapAt(m.layer.tileWraps,3*m.sourceToDraw.at_or(triangle,0));
    let x=address(core.atlas(f64_from_u32(region.x),f64_from_u32(region.width),u),wrap,false);
    let y=address(core.atlas(f64_from_u32(region.y),f64_from_u32(region.height),v),wrap,true);
    let image=m.layer.surface.atlas.image;
    return image.pixels.at_or(y*image.width+x,0);
}

// Retain rest positions and charts even on repeated poses. Normals are
// covectors, transformed per draw triangle rather than per shared vertex.
fn frame(pos:List<f64>,ids:List<u32>,i:u32)->core.Frame {
    return core.frame(mesh.point(pos,ids.at_or(i,0)),mesh.point(pos,ids.at_or(i+1,0)),mesh.point(pos,ids.at_or(i+2,0)));
}
fn posedNormals(m:SceneMesh,pos:List<f64>)->List<f64> {
    if length(m.normals)==0 {return [];}
    var out:Buffer<f64>=Buffer.empty();
    for face in m.draw {
        let rest=frame(m.rest,m.indices,face*3);
        let live=frame(pos,m.indices,face*3);
        for j in 0..3 {
            let n=mesh.point(m.normals,m.indices.at_or(face*3+j,0));
            out=mesh.write(out,geo.roundPoint(core.transport(rest,live,n)));
        }
    }
    return out.freeze();
}
fn moveVertices(data:List<f32>,ids:List<u32>,pos:List<f64>)->List<f32> {
    var out:Buffer<f32>=Buffer.empty();
    var at:u32=0;
    for id in ids {
        let p=mesh.point(pos,id);
        out=out.push(f32_from_f64(p.x)).push(f32_from_f64(p.y)).push(f32_from_f64(p.z))
            .push(data.at_or(at+3,f32_from_f64(0f64))).push(data.at_or(at+4,f32_from_f64(0f64)));
        at=at+5;
    }
    return out.freeze();
}
pub fn pose(m:SceneMesh,input:List<f64>)->Result<SceneMesh,String> {
    let positions=positionsOf(input,length(m.rest))?;
    let surface=m.layer.surface;
    let vertices=moveVertices(surface.vertices,m.drawIndices,positions);
    let history=sprite.markGeometryDirty(surface.geometry,vertices,None)?;
    let live=sprite.Mesh{..surface,vertices:vertices,geometry:history};
    let updated=Layer{..m.layer,surface:live,cornerNormals:posedNormals(m,positions)};
    return Ok(SceneMesh{..m,positions:positions,layer:updated,state:core.nextPose(box(positions),revision(m))});
}
pub fn withPose(m:SceneMesh,input:List<f64>,id:String,objectId:String)->Result<SceneMesh,String> {
    if !name(id)||!name(objectId) {return Err("Expected mesh and object IDs");}
    let fork=Layer{..m.layer,surface:sprite.forkGeometry(m.layer.surface),sceneMeshId:id,objectId:objectId};
    return pose(SceneMesh{..m,id:id,objectId:objectId,layer:fork},input);
}

record Influence {bone:u32,weight:f64,}
pub fn rigid(bone:u32)->List<Influence> {return [Influence{bone:bone,weight:1f64}];}
record Skin {mesh:SceneMesh,rows:List<List<core.BoneWeight>>,lastBone:f64,}
pub fn skin(m:SceneMesh,influences:List<List<Influence>>)->Result<Skin,String> {
    if length(influences)!=m.vertices {return Err("Expected one weight row per vertex");}
    var rows:Buffer<List<core.BoneWeight>>=Buffer.empty();
    var last:f64=0f64;
    var valid:Bool=true;
    for row in influences {
        valid=valid && length(row)>0 && length(row)<=4 && foldl(row,true,fn(b)=>fn(ok)=>ok&&unit(b.weight));
        let bound=core.bindWeights(row.map(fn(b)=>core.UV{x:f64_from_u32(b.bone),y:b.weight}),last);
        valid=valid && bound.valid;
        last=bound.last;
        rows=rows.push(bound.influences);
    }
    if !valid {return Err("Expected one to four unit weights with positive sum");}
    return Ok(Skin{mesh:m,rows:rows.freeze(),lastBone:last});
}
fn bone(data:List<f64>,w:core.BoneWeight)->core.MatrixSample {
    let i=quot_or(math.unsigned(w.bone),3,0);
    let axes=r.Matrix{x:mesh.point(data,i),y:mesh.point(data,i+1),z:mesh.point(data,i+2)};
    return core.MatrixSample{axes:axes,offset:mesh.point(data,i+3),weight:w.weight};
}
pub fn poseSkin(s:Skin,matrices:List<f64>,shape:Option<List<f64>>)->Result<Skin,String> {
    if rem_or(length(matrices),12,0)!=0 || f64_from_u32(length(matrices))<(s.lastBone+1f64)*12f64 || !allFinite(matrices) {
        return Err("Expected a finite twelve-value matrix per bone");
    }
    let base=positionsOf(shape.fold(fn(points)=>points,fn(u)=>s.mesh.rest),length(s.mesh.rest))?;
    let points=s.rows.map_indexed(fn(i)=>fn(row)=>core.deform(mesh.point(base,i),row.map(fn(w)=>bone(matrices,w))));
    let posed=pose(s.mesh,mesh.flatten(points))?;
    return Ok(Skin{..s,mesh:posed});
}

// A chart and a clipped brush both retain source vertex IDs. Sampling
// accepts the latest mesh value so neither needs rebinding after pose().
record Root {vertices:List<u32>,weights:r.Point,}
record Projection {p:r.Point,n:r.Point,}
record Anchor {triangle:u32,root:Root,ab:core.UV,ac:core.UV,det:f64,}
record Sample {p:r.Point,n:r.Point,tangent:r.Point,bitangent:r.Point,triangle:u32,weights:r.Point,}
record Chart {indices:List<u32>,uvs:List<f64>,}
pub fn layoutAnchors(m:SceneMesh,set:u32)->Result<Chart,String> {
    let data=coords(m.layouts,set);
    if length(data)==0 {return Err("Unknown scene UV set");}
    return Ok(Chart{indices:m.indices,uvs:data});
}
pub fn uvAnchors(m:SceneMesh,channel:String)->Result<Chart,String> {
    if !io.binding(channel,mask(channel)) {return Err("Unknown UV channel");}
    return layoutAnchors(m,resolve(m.bindings,channel));
}
fn vertex(chart:Chart,index:u32)->core.UV {
    let i=chart.indices.at_or(index,0)*2;
    return core.UV{x:chart.uvs.at_or(i,0f64),y:chart.uvs.at_or(i+1,0f64)};
}
fn corners(chart:Chart,i:u32)->List<u32> {
    return [chart.indices.at_or(i,0),chart.indices.at_or(i+1,0),chart.indices.at_or(i+2,0)];
}
fn anchorAt(chart:Chart,uv:core.UV,triangle:u32)->Option<Anchor> {
    let i=triangle*3;
    let a=vertex(chart,i);
    let b=vertex(chart,i+1);
    let c=vertex(chart,i+2);
    let det=core.area(a,b,c);
    if math.abs(det)<=1e-12f64 {return None;}
    let ab=core.UV{x:b.x-a.x,y:b.y-a.y};
    let ac=core.UV{x:c.x-a.x,y:c.y-a.y};
    let bound=core.anchor(uv,a,ab,ac,det);
    if !bound.inside {return None;}
    let root=Root{vertices:corners(chart,i),weights:bound.weights};
    return Some(Anchor{triangle:triangle,root:root,ab:ab,ac:ac,det:det});
}
pub fn bind(chart:Chart,uv:core.UV,triangle:Option<u32>)->Result<Option<Anchor>,String> {
    let count=quot_or(length(chart.indices),3,0);
    let id=triangle.fold(fn(i)=>i,fn(u)=>count);
    if triangle.fold(fn(i)=>i>=count,fn(u)=>false) {return Err("Unknown authored triangle");}
    if id<count {return Ok(anchorAt(chart,uv,id));}
    let missing:Option<Anchor>=None;
    return Ok(repeat_until(count,missing,fn(found)=>found.fold(fn(a)=>true,fn(u)=>false),fn(i)=>fn(prev)=>anchorAt(chart,uv,i)));
}
fn weighted(pos:List<f64>,root:Root)->r.Point {
    let ids=root.vertices;
    let a=r.scale(mesh.point(pos,ids.at_or(0,0)),root.weights.x);
    let b=r.scale(mesh.point(pos,ids.at_or(1,0)),root.weights.y);
    let c=r.scale(mesh.point(pos,ids.at_or(2,0)),root.weights.z);
    return r.add(r.add(a,b),c);
}
pub fn sampleProjection(m:SceneMesh,root:Root)->Option<Projection> {
    let basis=frame(m.positions,root.vertices,0);
    let normal=r.cross(basis.u,basis.v);
    if math.len(normal)<=1e-12f64 {return None;}
    return Some(Projection{p:weighted(m.positions,root),n:math.unit(normal)});
}
pub fn sample(m:SceneMesh,a:Anchor)->Option<Sample> {
    let basis=frame(m.positions,a.root.vertices,0);
    let normal=r.cross(basis.u,basis.v);
    let area=math.len(normal);
    if core.collapsed(area,math.len(basis.u),math.len(basis.v)) {return None;}
    let t=r.sub(r.scale(basis.u,a.ac.y),r.scale(basis.v,a.ab.y));
    let b=r.sub(r.scale(basis.v,a.ab.x),r.scale(basis.u,a.ac.x));
    return Some(Sample{p:weighted(m.positions,a.root),n:r.scale(normal,1f64/area),
        tangent:r.scale(t,1f64/a.det),bitangent:r.scale(b,1f64/a.det),triangle:a.triangle,weights:a.root.weights});
}

record Rect {min:core.UV,max:core.UV,}
record Brush {anchors:List<Root>,points:List<f64>,uvs:List<f64>,triangles:List<u32>,}
record Corner {uv:core.UV,weights:r.Point,}
fn validRect(b:Rect)->Bool {
    return is_finite(b.min.x)&&is_finite(b.min.y)&&is_finite(b.max.x)&&is_finite(b.max.y) &&
        b.max.x-b.min.x>=1e-8f64 && b.max.y-b.min.y>=1e-8f64;
}
fn overlap(a:Rect,b:Rect)->Rect {
    return Rect{min:core.UV{x:r.max(a.min.x,b.min.x),y:r.max(a.min.y,b.min.y)},
        max:core.UV{x:r.min(a.max.x,b.max.x),y:r.min(a.max.y,b.max.y)}};
}
fn axis(uv:core.UV,y:Bool)->f64 {return if y {uv.y} else {uv.x};}
fn cut(polygon:List<Corner>,y:Bool,edge:f64,sign:f64)->List<Corner> {
    var out:Buffer<Corner>=Buffer.empty();
    var i:u32=0;
    for a in polygon {
        let b=polygon.at_or(rem_or(i+1,length(polygon),0),a);
        let step=core.clip(axis(a.uv,y),axis(b.uv,y),edge,sign);
        if step.keep {out=out.push(a);}
        if step.split {
            let t=step.fraction;
            let p=core.UV{x:core.mix(a.uv.x,b.uv.x,t),y:core.mix(a.uv.y,b.uv.y,t)};
            out=out.push(Corner{uv:p,weights:math.lerp(a.weights,b.weights,t)});
        }
        i=i+1;
    }
    return out.freeze();
}
fn polygon(chart:Chart,i:u32,b:Rect)->List<Corner> {
    let tri=[Corner{uv:vertex(chart,i),weights:r.point(1f64,0f64,0f64)},
        Corner{uv:vertex(chart,i+1),weights:r.point(0f64,1f64,0f64)},
        Corner{uv:vertex(chart,i+2),weights:r.point(0f64,0f64,1f64)}];
    let x=cut(cut(tri,false,b.min.x,1f64),false,b.max.x,-1f64);
    return cut(cut(x,true,b.min.y,1f64),true,b.max.y,-1f64);
}
fn fan(poly:List<Corner>,base:u32)->List<u32> {
    if length(poly)<3 {return [];}
    let a=poly.at_or(0,Corner{uv:core.UV{x:0f64,y:0f64},weights:r.zero()});
    var faces:Buffer<u32>=Buffer.empty();
    for i in profile.indices(length(poly)-2) {
        if math.abs(core.area(a.uv,poly.at_or(i+1,a).uv,poly.at_or(i+2,a).uv))>1e-14f64 {
            faces=faces.push(base).push(base+i+1).push(base+i+2);
        }
    }
    return faces.freeze();
}
// Optional feature IDs are in draw order like SpriteSurface.featureFaces.
record Filter {material:Option<String>,face:Option<String>,featureFaces:List<String>,limit:Option<Rect>,}
pub fn unrestricted()->Filter {return Filter{material:None,face:None,featureFaces:[],limit:None};}
fn scope(m:SceneMesh,filter:Filter)->Result<List<Bool>,String> {
    let faces=if length(filter.featureFaces)==0 {m.layer.featureFaces} else {filter.featureFaces};
    let target=filter.face.fold(fn(s)=>s,fn(u)=>"");
    if target=="" && filter.face==None {return Ok(buffer_fill(m.triangles,true).freeze());}
    var active:Buffer<Bool>=buffer_fill(m.triangles,false);
    var count:u32=0;
    for i in profile.indices(m.triangles) {
        if i<length(faces)&&faces.at_or(i,"")==target {
            active=active.set(m.draw.at_or(i,0),true);
            count=count+1;
        }
    }
    if count==0 {return Err("Unknown retained mesh face");}
    return Ok(active.freeze());
}
pub fn clipUV(m:SceneMesh,chart:Chart,rect:Rect,filter:Filter)->Result<Brush,String> {
    if !validRect(rect)||!filter.limit.fold(fn(b)=>validRect(b),fn(u)=>true) {return Err("Invalid UV rectangle");}
    let material=filter.material.fold(fn(s)=>s,fn(u)=>"");
    if filter.material!=None && !foldl(m.materials,false,fn(s)=>fn(found)=>found||s==material) {return Err("Unknown mesh material");}
    let active=scope(m,filter)?;
    let limit=filter.limit.fold(fn(b)=>overlap(rect,b),fn(u)=>rect);
    return clipped(m,chart,rect,limit,active,material);
}
fn clipped(m:SceneMesh,chart:Chart,rect:Rect,limit:Rect,active:List<Bool>,material:String)->Result<Brush,String> {
    var out:Stroke=Stroke{anchors:Buffer.empty(),texture:Buffer.empty(),triangles:Buffer.empty(),base:0,count:0};
    let n=if limit.min.x<limit.max.x&&limit.min.y<limit.max.y {m.triangles} else {0};
    for f in profile.indices(n) {
        if out.count<=24576 && active.at_or(f,false) && (material=="" || m.materials.at_or(m.slots.at_or(f,0),"")==material) {
            out=appendFace(out,polygon(chart,f*3,limit),corners(chart,f*3),rect);
        }
    }
    if out.count>24576 {return Err("A UV brush exceeds 8192 clipped mesh triangles");}
    let roots=out.anchors.freeze();
    return Ok(Brush{anchors:roots,triangles:out.triangles.freeze(),uvs:geo.make(out.texture.freeze()),
        points:geo.make(mesh.flatten(roots.map(fn(root)=>weighted(m.rest,root))))});
}
record Stroke {anchors:Buffer<Root>,texture:Buffer<f64>,triangles:Buffer<u32>,base:u32,count:u32,}
fn appendFace(out:Stroke,poly:List<Corner>,ids:List<u32>,rect:Rect)->Stroke {
    let indices=fan(poly,out.base);
    if length(indices)==0 {return out;}
    var anchors:Buffer<Root>=out.anchors;
    var texture:Buffer<f64>=out.texture;
    var triangles:Buffer<u32>=out.triangles;
    for i in indices {triangles=triangles.push(i);}
    for c in poly {
        anchors=anchors.push(Root{vertices:ids,weights:c.weights});
        texture=texture.push(core.texture(c.uv.x,rect.min.x,rect.max.x)).push(core.texture(c.uv.y,rect.min.y,rect.max.y));
    }
    return Stroke{anchors:anchors,texture:texture,triangles:triangles,base:out.base+length(poly),count:out.count+length(indices)};
}

// A rule index is the identity of the JS wrap object. Shared rules can
// coalesce across faces, but never across material chart boundaries.
record Wrap {rect:sprite.Rect,u:u32,v:u32,repeats:core.UV,offset:core.UV,}
record Axis {start:f64,size:f64,scale:f64,phase:f64,mode:u32,}
record Mapping {u:Axis,v:Axis,}
record Range {first:u32,end:u32,mapping:Mapping,}
fn validAxis(mode:u32,repeats:f64,offset:f64)->Bool {
    return (mode==0||mode==2||mode==3) && repeats>0f64 && repeats<=4096f64 && math.abs(offset)<=4096f64;
}
fn validWrap(w:Wrap)->Bool {
    return w.rect.width>0&&w.rect.height>0&&validAxis(w.u,w.repeats.x,w.offset.x)&&validAxis(w.v,w.repeats.y,w.offset.y);
}
fn fits(region:sprite.Rect,rect:sprite.Rect)->Bool {
    let local=core.Shape_wrapFits_0{x:f64_from_u32(rect.x),y:f64_from_u32(rect.y),
        width:f64_from_u32(rect.width),height:f64_from_u32(rect.height)};
    return core.wrapFits(local,f64_from_u32(region.width),f64_from_u32(region.height));
}
fn mapped(start:u32,size:u32,mode:u32,repeats:f64,offset:f64)->Axis {
    let n=f64_from_u32(size);
    return Axis{start:f64_from_u32(start),size:n,mode:mode,scale:if size==1 {0f64} else {n*repeats/(n-1f64)},phase:n*offset};
}
fn mapping(region:sprite.Rect,w:Wrap)->Mapping {
    return Mapping{u:mapped(region.x+w.rect.x,w.rect.width,w.u,w.repeats.x,w.offset.x),
        v:mapped(region.y+w.rect.y,w.rect.height,w.v,w.repeats.y,w.offset.y)};
}
fn ranges(out:Buffer<Range>,group:core.DrawGroup,region:sprite.Rect,rules:List<Wrap>,refs:List<Option<u32>>)->Buffer<Range> {
    let none=length(rules);
    let blank=Wrap{rect:sprite.whole(0,0),u:0,v:0,repeats:core.UV{x:1f64,y:1f64},offset:core.UV{x:0f64,y:0f64}};
    var result:Buffer<Range>=out;
    var prior:u32=none;
    var start:u32=group.start;
    for i in profile.indices(quot_or(group.end-group.start,3,0)+1) {
        let at=group.start+i*3;
        let id=refs.at_or(quot_or(at,3,0),None).fold(fn(k)=>k,fn(u)=>none);
        let next=if at<group.end&&id<none&&fits(region,rules.at_or(id,blank).rect) {id} else {none};
        if prior!=next {
            if prior<none {
                result=result.push(Range{first:start,end:at,mapping:mapping(region,rules.at_or(prior,blank))});
            }
            start=at;
            prior=next;
        }
    }
    return result;
}
// refs is the per-draw-face lookup result, including None for unbound faces.
pub fn bindTileWraps(m:SceneMesh,rules:List<Wrap>,refs:List<Option<u32>>)->Result<SceneMesh,String> {
    if length(refs)!=m.triangles || !foldl(rules,true,fn(w)=>fn(ok)=>ok&&validWrap(w)) ||
        !foldl(refs,true,fn(id)=>fn(ok)=>ok&&id.fold(fn(i)=>i<length(rules),fn(u)=>true)) {return Err("Invalid tile wrap");}
    var out:Buffer<Range>=Buffer.empty();
    for group in m.layer.groups {
        out=ranges(out,group,m.layer.regions.at_or(group.material,sprite.whole(0,0)),rules,refs);
    }
    let rows=out.freeze();
    if length(rows)==0 {return Ok(m);}
    return Ok(SceneMesh{..m,layer:Layer{..m.layer,tileWraps:rows}});
}
fn wrapAt(rows:List<Range>,i:u32)->Option<Mapping> {
    let missing:Option<Mapping>=None;
    return foldl(rows,missing,fn(row)=>fn(prev)=>if row.first<=i && i<row.end {Some(row.mapping)} else {prev});
}
fn address(p:f64,w:Option<Mapping>,y:Bool)->u32 {
    return math.unsigned(w.fold(fn(m)=>sampleAxis(p,if y {m.v} else {m.u}),fn(u)=>floor(p)));
}
fn sampleAxis(p:f64,a:Axis)->f64 {return core.sampleTile(p,a.start,a.size,a.scale,a.phase,f64_from_u32(a.mode));}

// Multiple face names may refer to a single wrap rule. Resolve names
// after draw sorting, preserving rule identity for adjacent ranges.
record FaceRule {face:String,rule:u32,}
pub fn bindFaces(m:SceneMesh,rules:List<Wrap>,byFace:List<FaceRule>)->Result<SceneMesh,String> {
    if length(m.layer.featureFaces)!=m.triangles {return Err("Expected retained feature faces");}
    let missing:Option<u32>=None;
    let refs=m.layer.featureFaces.map(fn(id)=>foldl(byFace,missing,fn(pair)=>fn(prev)=>
        if pair.face==id {Some(pair.rule)} else {prev}));
    return bindTileWraps(m,rules,refs);
}

// The sprite transfer planner tracks vertex and corner-normal streams
// independently. A retained mesh pose updates both at the same revision.
pub fn upload(m:SceneMesh,surface:u64,cycle:u64,prior:Option<sprite.Resident>)->Result<sprite.Plan,String> {
    let count=length(m.drawIndices);
    let c=sprite.Channels{..sprite.channels(surface),cycle:cycle,normalWords:length(m.layer.cornerNormals),
        playerCorners:count,actors:Some([sprite.Range{first:0,count:count}]),travelerRevision:revision(m)};
    return sprite.refresh(m.layer.surface,c,prior);
}

record Geometry {positions:List<f64>,indices:List<u32>,}
pub fn geometry(m:SceneMesh)->Geometry {return Geometry{positions:m.positions,indices:m.indices};}
pub fn depthProxy(id:String,objectId:String,g:Geometry)->Result<SceneMesh,String> {
    let data=mesh.source(g.positions,g.indices);
    let count=quot_or(length(g.positions),3,0);
    if count>750000 {return Err("Proxy exceeds vertex budget");}
    let raw=mesh.Mesh{..data,uvs:buffer_fill(count*2,0f64).freeze()};
    return create(Input{..input(id,raw,[solid("proxy",16777215)]),objectId:objectId});
}
// Keys carry the source object identity across authored, derived and
// retained lists. Distinct assets can share an ID between those lists.
record Proxy {key:u64,mesh:SceneMesh,}
record Definition {enabled:Bool,meshes:List<Proxy>,tolerance:Option<f64>,}
record Plan {meshes:List<SceneMesh>,tolerance:f64,}
pub fn proxyPlan(enabled:Bool,definition:Option<Definition>,override:Option<f64>,derived:List<Proxy>,retained:List<Proxy>)->Result<Option<Plan>,String> {
    if !enabled || definition.fold(fn(d)=>!d.enabled,fn(u)=>false) {return Ok(None);}
    if definition==None&&length(derived)==0&&length(retained)==0 {return Ok(None);}
    let def=definition.fold(fn(d)=>d,fn(u)=>Definition{enabled:true,meshes:[],tolerance:None});
    let tolerance=override.fold(fn(v)=>v,fn(u)=>def.tolerance.fold(fn(v)=>v,fn(v)=>0.03f64));
    if !is_finite(tolerance)||tolerance<0f64 {return Err("Invalid proxy depth tolerance");}
    let checked=listMeshes(def.meshes.map(fn(v)=>v.mesh),true,[])?;
    if length(checked)+length(derived)+length(retained)==0 {return Ok(None);}
    var seen:Map<u64,Bool>=Map.empty();
    var out:Buffer<SceneMesh>=Buffer.empty();
    for row in def.meshes.concat(derived).concat(retained) {
        if !seen.get_or(row.key,false) {
            seen=seen.set(row.key,true);
            out=out.push(row.mesh);
        }
    }
    return Ok(Some(Plan{meshes:out.freeze(),tolerance:tolerance}));
}
