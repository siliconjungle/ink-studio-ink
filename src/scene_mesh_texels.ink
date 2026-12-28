module Studio.SceneMeshTexels;
import "scene_meshes.ink" as s;
import "scene_mesh.ink" as mesh;
import "scene_mesh_scan.ink" as scan;
import "sprite_surface.ink" as sprite;
import "portlook_batch.ink" as batch;
import "portlook_core.ink" as look;
import "geometry_math.ink" as math;
import "rig.ink" as r;

// Object-texel bakes use object-local normals. The adapter supplies stable
// identity keys for the JS bake and its separately retained geometry.
// Use RGBA words for normals and pigment, flat bytes for scalar maps and emission.
record Binding {cells:u64,points:u64,uvs:u64,triangles:u64,triangleCells:u64,}
record Bake {
    key:u64,binding:Binding,width:u32,height:u32,cells:List<Bool>,points:List<f64>,triangles:List<u32>,
    uvs:List<f64>,triangleCells:List<u32>,rgba:List<u32>,normal:List<u32>,roughness:List<u32>,
    metalness:List<u32>,emission:List<u32>,
}
record Lighting {ambient:f64,specular:f64,light:r.Point,variance:f64,protectCoverage:f64,}
record Options {id:String,objectId:String,materialId:String,partId:Option<String>,emissionStrength:f64,lighting:Lighting,}
pub fn options(id:String)->Options {
    let rule=Lighting{ambient:0.25f64,specular:0.42f64,light:r.point(-0.45f64,0.66f64,0.6f64),variance:1f64,protectCoverage:0.06f64};
    return Options{id:id,objectId:id,materialId:id,partId:None,emissionStrength:1f64,lighting:rule};
}
record Bound {mesh:s.SceneMesh,bake:Bake,options:Options,}
fn bytes(data:List<u32>)->Bool {return foldl(data,true,fn(v)=>fn(ok)=>ok&&v<=255);}
fn valid(b:Bake)->Bool {
    if b.width==0||b.height==0||b.width>1024||b.height>1024 {return false;}
    let n=b.width*b.height;
    return length(b.rgba)==n && length(b.normal)==n && length(b.roughness)==n &&
        (length(b.metalness)==0||length(b.metalness)==n) &&
        (length(b.emission)==3*n||length(b.emission)==4*n) &&
        bytes(b.roughness)&&bytes(b.metalness)&&bytes(b.emission);
}
fn lighting(o:Options)->Bool {
    let l=o.lighting;
    return s.unit(l.ambient)&&l.specular>=0f64&&l.specular<=4f64&&l.variance>=0f64&&l.variance<=4f64 &&
        l.protectCoverage>0f64&&l.protectCoverage<=1f64&&math.len(l.light)>=1e-8f64&&is_finite(math.len(l.light)) &&
        o.emissionStrength>=0f64&&o.emissionStrength<=1024f64;
}
fn bind(m:s.SceneMesh,b:Bake,o:Options,atlas:sprite.Atlas)->Bound {
    let surface=sprite.Mesh{..m.layer.surface,atlas:atlas,normalPixels:b.normal.map(fn(w)=>s.abgr(w))};
    let layer=s.Layer{..m.layer,surface:surface};
    return Bound{mesh:s.SceneMesh{..m,layer:layer},bake:b,options:o};
}
pub fn fromObjectTexels(b:Bake,o:Options)->Result<Bound,String> {
    if !valid(b)||!lighting(o) {return Err("Expected a relightable object texel bake");}
    let src=mesh.Mesh{..mesh.source(b.points,b.triangles),uvs:b.uvs};
    let mat=s.Material{..s.solid(o.materialId,16777215),width:b.width,height:b.height,pixels:b.rgba};
    let input=s.Input{..s.input(o.id,src,[mat]),partId:o.partId,objectId:o.objectId};
    let m=s.create(input)?;
    return Ok(bind(m,b,o,m.layer.surface.atlas));
}
fn sameGeometry(a:Bake,b:Bake)->Bool {
    return a.binding==b.binding && a.width==b.width && a.height==b.height &&
        a.cells==b.cells && a.points==b.points && a.uvs==b.uvs && a.triangles==b.triangles && a.triangleCells==b.triangleCells;
}
pub fn updateObjectTexels(a:Bound,b:Bake)->Result<Bound,String> {
    if !sameGeometry(a.bake,b) {return Err("Object texel edits must retain the bound cells and geometry");}
    if a.bake.key==b.key {return Ok(a);}
    if !valid(b) {return Err("Invalid relightable channels");}
    let patch=sprite.Raster{width:b.width,height:b.height,pixels:b.rgba.map(fn(w)=>s.abgr(w))};
    let atlas=sprite.update(a.mesh.layer.surface.atlas,sprite.whole(b.width,b.height),patch)?;
    return Ok(bind(a.mesh,b,a.options,atlas));
}
fn values(data:List<u32>)->List<f64> {return data.map(fn(v)=>f64_from_u32(v));}
pub fn semanticLevels(a:Bound)->List<batch.Image> {
    let b=a.bake;
    let light=a.options.lighting;
    let rule=look.MipRule{variance:light.variance,coverage:light.protectCoverage,palette:[],protect:[],normal:true,
        scan:false,rough:0.65f64,metal:0f64,perPixel:quot_or(length(b.emission),length(b.rgba),0)};
    let atlas=a.mesh.layer.surface.atlas.image;
    let src=look.SourceRow{pigment:scan.bytes(atlas.pixels.map(fn(w)=>s.abgr(w))),normal:scan.bytes(b.normal),appearance:[],
        indices:[],roughness:values(b.roughness),metal:values(b.metalness),emission:values(b.emission)};
    return batch.chain(b.width,b.height,rule,src,batch.colors());
}

record Source {kind:String,asset:String,object:String,part:Option<String>,primitive:u32,}
record Passes {w:u32,h:u32,sourceSurface:List<u32>,sourceTriangle:List<i32>,surfaceSources:List<Source>,}
record Frame {w:u32,h:u32,cellAt:List<i32>,}
fn belongs(m:s.SceneMesh,row:Source)->Bool {
    return row.kind=="mesh" && row.asset==m.id && row.object==m.objectId && row.part==m.partId && rem_or(row.primitive,3,0)==0;
}
fn cell(b:Bake,triangle:u32)->i32 {
    let i=b.triangles.at_or(triangle*3,0)*2;
    let x=math.unsigned(look.texelX(b.uvs.at_or(i,0f64),f64_from_u32(b.width)));
    let y=math.unsigned(look.texelX(b.uvs.at_or(i+1,0f64),f64_from_u32(b.height)));
    let id=b.triangleCells.at_or(triangle,x+y*b.width);
    return if b.cells.at_or(id,false) {i32_from_f64(f64_from_u32(id)).fold(fn(v)=>v,fn(u)=>-1)} else {-1};
}
fn locate(a:Bound,starts:List<u32>,surface:u32,triangle:i32)->i32 {
    let start=starts.at_or(surface,a.mesh.triangles);
    if start>=a.mesh.triangles || triangle<0 {return -1;}
    let index=u32_from_f64(f64_from_i32(triangle)).fold(fn(v)=>v,fn(u)=>a.mesh.triangles);
    return s.sourceTriangle(a.mesh,start+index).fold(fn(id)=>cell(a.bake,id),fn(u)=>-1);
}
pub fn objectTexelFrame(a:Bound,frame:Passes,expected:Option<Binding>)->Result<Frame,String> {
    let binding=a.bake.binding;
    if expected.fold(fn(e)=>e.cells!=binding.cells||e.triangles!=binding.triangles,fn(u)=>false) {return Err("Unrelated object texel bake");}
    let count=frame.w*frame.h;
    if frame.w==0||frame.h==0||frame.w>quot_or(4000000,frame.h,0)||length(frame.sourceSurface)!=count||
        length(frame.sourceTriangle)!=count {return Err("Expected native-grid source surface passes");}
    let starts=frame.surfaceSources.map(fn(row)=>if belongs(a.mesh,row) {quot_or(row.primitive,3,0)} else {a.mesh.triangles});
    let ids=frame.sourceTriangle.map_indexed(fn(i)=>fn(triangle)=>locate(a,starts,frame.sourceSurface.at_or(i,0),triangle));
    return Ok(Frame{w:frame.w,h:frame.h,cellAt:ids});
}

// Use the same resolved levels as the upload. Retain strength as a shading
// parameter so changing it does not quantize the source emission map.
pub fn colorAt(a:Bound,images:List<batch.Image>,u:f64,v:f64,footprint:f64,normal:r.Point,view:r.Point)->Option<r.Point> {
    let hit=scan.sampleLevels(images,u,v,footprint,a.options.emissionStrength);
    return hit.fold(fn(value)=>Some(shade(a.options.lighting,value,normal,view)),fn(unit)=>None);
}
fn shade(rule:Lighting,v:look.Sample,normal:r.Point,view:r.Point)->r.Point {
    let material=look.Material{roughness:v.roughness,emission:v.emission,sheen:rule.specular,captured:[],
        daylight:true,ambient:rule.ambient,custom:false,intensity:1f64,floatLight:false,appearance:0f64,
        source:[],angles:[],position:[],irradiance:[],highlight:[]};
    let color=look.mipLighting(v.color,scan.vec(normal),scan.vec(view),scan.vec(math.unit(rule.light)),material);
    return mesh.point(color,0);
}
