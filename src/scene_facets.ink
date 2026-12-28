module Studio.SceneFacets;
import "rig.ink" as r;
import "scene_mesh.ink" as mesh;
import "scene_shapes.ink" as shapes;
import "geometry_spatial.ink" as space;
import "geometry_math.ink" as math;
import "geometry_mesh.ink" as geo;
import "geometry_interchange.ink" as io;
import "geometry_surface_nets.ink" as nets;
import "portscene_blocks.ink" as b;
import "portscene_core.ink" as core;

// p76 and p80 use the same triangle paint stage. Palette entries are RGB
// bytes, unlike the normalized material entries in a finished mesh.
record Paint {palette:List<r.Point>,grouping:String,normalAngle:f64,groupSize:f64,seed:u32,variation:f64,}
pub fn paint()->Paint {
    return Paint{palette:[r.point(73f64,105f64,117f64),r.point(119f64,147f64,134f64),r.point(213f64,179f64,122f64)],
        grouping:"normal",normalAngle:0.35f64,groupSize:0.6f64,seed:1,variation:0f64};
}
record Sampling {size:r.Point,orientation:r.Point,origin:Option<r.Point>,iso:f64,maxCells:u32,maxSamples:u32,}
fn uniform(x:f64)->r.Point {return r.point(x,x,x);}
pub fn sampling(voxel:Bool)->Sampling {
    return Sampling{size:uniform(if voxel {0.2f64} else {0.3f64}),orientation:r.zero(),origin:None,iso:0f64,
        maxCells:if voxel {200000} else {150000},maxSamples:if voxel {200000} else {2000000}};
}
record Options {sampling:Sampling,method:String,refine:u32,maxFacets:u32,maxVertices:u32,}
pub fn options()->Options {return Options{sampling:sampling(false),method:"dualContour",refine:2,maxFacets:50000,maxVertices:100000};}
record Blocks {sampling:Sampling,mode:String,axis:u32,side:f64,thickness:f64,closed:Bool,gap:f64,maxBlocks:u32,maxFaces:u32,}
pub fn blocks()->Blocks {return Blocks{sampling:sampling(true),mode:"cubes",axis:1,side:1f64,thickness:0.12f64,closed:false,gap:0f64,maxBlocks:30000,maxFaces:180000};}
record Plan {bounds:Option<space.Box>,method:String,activeCells:u32,size:r.Point,orientation:r.Point,vertices:List<r.Point>,facets:List<core.Facet>,samples:u32,cells:u32,}
record Voxels {grid:b.Grid,blocks:List<b.Block>,faces:List<b.Face>,bounds:Option<space.Box>,samples:u32,cells:u32,splats:u32,mode:String,}
fn valid(p:r.Point)->Bool {return math.largest(p)<=1e6f64&&is_finite(p.x)&&is_finite(p.y)&&is_finite(p.z);}
fn smallest(p:r.Point)->f64 {return r.min(p.x,r.min(p.y,p.z));}
fn grid(bounds:space.Box,o:Sampling,voxel:Bool)->Result<b.Grid,String> {
    let center=if voxel {r.zero()} else {r.scale(r.add(bounds.min,bounds.max),0.5f64)};
    let at=o.origin.fold(fn(v)=>v,fn(unit)=>center);
    if !shapes.domain(bounds)||!valid(at)||!valid(o.orientation)||!valid(bounds.min)||!valid(bounds.max)||!is_finite(o.iso) {
        return Err("Expected a finite sampling volume");
    }
    let lo=smallest(o.size);
    if !valid(o.size)||math.largest(o.size)>1e4f64||lo<(if voxel {0.001f64} else {0.0001f64})||(!voxel&&math.largest(o.size)>32f64*lo) {
        return Err("Invalid cell size or aspect ratio");
    }
    return lattice(bounds,o,at);
}
fn lattice(bounds:space.Box,o:Sampling,at:r.Point)->Result<b.Grid,String> {
    let axes=space.local(r.zero(),o.orientation,uniform(1f64)).axes;
    let v=core.volume(core.lattice(axes,at,o.size,bounds.min,bounds.max));
    if v.cells>f64_from_u32(o.maxCells)||v.cells<1f64||o.maxSamples==0 {return Err("Cell budget exceeded before sampling");}
    return Ok(b.Grid{axes:axes,origin:at,min:v.min,dims:v.dims,size:o.size,gap:0f64,closed:false});
}
fn allowed(n:u32,limit:u32)->Bool {return n>0&&n<=limit;}
fn validBlocks(o:Blocks)->Bool {
    return (o.mode=="cubes"||o.mode=="slabs"||o.mode=="columns"||o.mode=="relief")&&o.axis<=2&&math.abs(o.side)==1f64&&
        o.thickness>=0.001f64&&o.thickness<=1e4f64&&o.gap>=0f64&&o.gap<=0.8f64&&allowed(o.maxBlocks,100000)&&
        allowed(o.maxFaces,250000)&&allowed(o.sampling.maxCells,2000000)&&allowed(o.sampling.maxSamples,2000000);
}
record Lattice {min:r.Point,dims:r.Point,size:r.Point,origin:r.Point,orientation:r.Point,}
fn integer(n:f64)->Bool {return math.abs(n)<=9007199254740991f64&&floor(n)==n;}
fn extent(start:f64,n:f64)->Bool {
    return integer(start)&&integer(n)&&n>=1f64&&n<=2000000f64&&integer(start+n);
}
pub fn fromMask(mask:List<u32>,l:Lattice,o:Blocks,samples:u32)->Result<Voxels,String> {
    if !valid(l.origin)||!valid(l.orientation)||!valid(l.size)||smallest(l.size)<0.001f64||math.largest(l.size)>1e4f64||
        !extent(l.min.x,l.dims.x)||!extent(l.min.y,l.dims.y)||!extent(l.min.z,l.dims.z)||b.cells(l.dims)>2000000f64 {
        return Err("Invalid block grid");
    }
    // Raw masks have no sampling budget. Only the block and face budgets apply.
    if !validBlocks(Blocks{..o,sampling:sampling(true)})||samples>length(mask)||f64_from_u32(length(mask))!=b.cells(l.dims)||
        !foldl(mask,true,fn(x)=>fn(ok)=>ok&&x<=1) {return Err("Invalid voxel mask or block options");}
    let axes=space.local(r.zero(),l.orientation,uniform(1f64)).axes;
    let g=b.Grid{axes:axes,origin:l.origin,min:l.min,dims:l.dims,size:l.size,closed:o.closed,gap:o.gap};
    return build(g,o,mask,samples);
}
fn build(g:b.Grid,o:Blocks,mask:List<u32>,samples:u32)->Result<Voxels,String> {
    let rows=b.blocks(g,mask,o.mode,o.axis,o.side>0f64,o.thickness,o.maxBlocks);
    if length(rows)>o.maxBlocks {return Err("Block budget exceeded");}
    let s=b.surface(g,rows,mask,o.mode=="relief",o.maxFaces);
    if s.error!=0 {return Err("Face or coordinate budget exceeded");}
    return Ok(Voxels{grid:g,blocks:rows,faces:s.faces,bounds:if length(s.faces)>0 {Some(s.bounds)} else {None},
        samples:samples,cells:length(mask),splats:s.splats,mode:o.mode});
}
pub fn voxels(f:shapes.Field,o:Blocks)->Result<Voxels,String> {
    return sampled(f.bounds,o,fn(q)=>shapes.sample(f,q).value,quot_or(120000000,f.plan.work,0));
}
pub fn fromSdf(bounds:space.Box,o:Blocks,sample:fn(r.Point)->f64)->Result<Voxels,String> {
    return sampled(bounds,o,sample,2000000);
}
record Queries {grid:b.Grid,count:u32,sites:List<core.Site>,}
fn sampled(bounds:space.Box,o:Blocks,sample:fn(r.Point)->f64,budget:u32)->Result<Voxels,String> {
    let q=queries(bounds,o,budget)?;
    return occupy(o,q,q.sites.map(fn(site)=>sample(site.world)));
}
fn queries(bounds:space.Box,o:Blocks,budget:u32)->Result<Queries,String> {
    if !validBlocks(o) {return Err("Invalid voxel sampling settings");}
    let base=grid(bounds,o.sampling,true)?;
    let g=b.Grid{..base,gap:o.gap,closed:o.closed};
    let v=core.Volume{min:g.min,dims:g.dims,cells:b.cells(g.dims)};
    let count=math.unsigned(v.cells);
    if count>o.sampling.maxSamples {return Err("Cell/sample budget exceeded before sampling");}
    let box=core.Domain{min:bounds.min,max:bounds.max};
    let sites=core.sites(g.axes,g.origin,g.size,v,box,0,count);
    if length(sites)>budget {return Err("Field work budget exceeded");}
    return Ok(Queries{grid:g,count:count,sites:sites});
}
fn occupy(o:Blocks,q:Queries,values:List<f64>)->Result<Voxels,String> {
    let zero:u32=0;
    var mask:Buffer<u32>=buffer_fill(q.count,zero);
    var i:u32=0;
    var finite:Bool=true;
    for site in q.sites {
        let d=values.at_or(i,0f64);
        i=i+1;
        finite=finite&&is_finite(d);
        if d<=o.sampling.iso {mask=mask.set(site.index,1);}
    }
    if !finite {return Err("Distance sample must be finite");}
    return build(q.grid,o,mask.freeze(),length(q.sites));
}
fn world(g:b.Grid,p:r.Point)->r.Point {return core.facetWorld(g.axes,g.origin,g.size,p);}
pub fn facets(f:shapes.Field,o:Options)->Result<Plan,String> {
    let q=o.sampling;
    if o.refine>8||math.abs(q.iso)>1e6f64||(o.method!="surfaceNets"&&o.method!="dualContour") {return Err("Invalid facet extraction settings");}
    if !allowed(q.maxCells,1000000)||!allowed(q.maxSamples,14000000)||!allowed(o.maxVertices,1000000)||!allowed(o.maxFacets,500000) {
        return Err("Invalid facet budget");
    }
    let g=grid(f.bounds,q,false)?;
    return extract(f,g,q,o);
}
fn extract(f:shapes.Field,g:b.Grid,q:Sampling,o:Options)->Result<Plan,String> {
    let budget:u32=quot_or(120000000,f.plan.work,0);
    let opts=nets.Options{cell:1f64,iso:q.iso,refine:o.refine,maxCells:q.maxCells,maxSamples:if q.maxSamples<budget {q.maxSamples} else {budget},topology:true};
    let req=nets.Request{..nets.request(g.min,r.add(g.min,g.dims),opts),aligned:true,dualContour:o.method=="dualContour"};
    let result=nets.extract(fn(p)=>shapes.sample(f,world(g,p)).value,req)?;
    let s=result.surface;
    if length(s.points)>o.maxVertices||length(s.triangles)>o.maxFacets {return Err("Facet/vertex budget exceeded");}
    let pts=s.points.map(fn(p)=>world(g,p));
    if !foldl(pts,true,fn(p)=>fn(ok)=>ok&&valid(p)) {return Err("Invalid facet vertex");}
    return Ok(Plan{bounds:if length(pts)>0 {Some(geo.box(pts))} else {None},method:o.method,activeCells:length(s.active),
        size:q.size,orientation:q.orientation,vertices:pts,facets:core.compileFacets(pts,s.triangles),samples:s.samples,cells:math.unsigned(b.cells(g.dims))});
}
fn decimal(x:f64)->String {return if x==0f64 {"0"} else {mesh.text(x)};}
fn key(p:r.Point)->String {
    return string_concat(decimal(p.x),string_concat("/",string_concat(decimal(p.y),string_concat("/",decimal(p.z)))));
}
pub fn blockKey(row:b.Block)->String {return string_concat(key(row.label),string_concat(":",key(row.span)));}
fn group(f:core.Facet,p:Paint,keys:List<String>)->String {
    if p.grouping=="block" {return keys.at_or(quot_or(f.id,2,0),"");}
    if p.grouping=="facet" {return decimal(f64_from_u32(f.id));}
    if p.grouping=="spatial" {return key(core.facetGroup(f.center,p.groupSize,true));}
    return key(core.facetGroup(f.normal,math.sin(p.normalAngle),false));
}
// A typed color function may override a facet or defer to the seeded
// palette. Voxel callbacks see the original block and quad, before
// triangulation. Color values are bytes, like the JS callback contract.
record Voxel {block:b.Block,face:b.Face,}
record Context {node:u32,facet:core.Facet,group:String,voxel:Option<Voxel>,}
fn context(id:u32,f:core.Facet,name:String,voxels:List<Option<Voxel>>)->Context {
    let none:Option<Voxel>=None;
    let i:u32=quot_or(f.id,2,0);
    let voxel=voxels.at_or(i,none);
    return Context{node:id,facet:f,group:name,voxel:voxel};
}
fn hash(k:String,seed:u32)->u32 {
    return repeat_until(string_byte_len(k),seed,fn(h)=>false,fn(i)=>fn(h)=>(h^string_byte_at(k,i).fold(fn(n)=>n,fn(u)=>0))*16777619);
}
fn tint(k:String,p:Paint,override:Option<r.Point>)->r.Point {
    let h=hash(k,p.seed);
    let rgb=override.fold(fn(v)=>v,fn(u)=>p.palette.at_or(rem_or(h,length(p.palette),0),r.zero()));
    return core.facetTint(r.zero(),r.zero(),0f64,1f64,true,p.variation,h,rgb);
}
fn material(name:String,c:r.Point)->io.Material {return io.Material{name:name,rgb:r.point(c.x/255f64,c.y/255f64,c.z/255f64)};}
record Batch {plan:Plan,paint:Paint,keys:List<String>,rows:List<Option<Voxel>>,}
pub fn inputs(batch:Batch,id:u32)->List<Context> {
    return batch.plan.facets.map(fn(f)=>context(id,f,group(f,batch.paint,batch.keys),batch.rows));
}
pub fn resolve(batch:Batch,values:List<Option<r.Point>>)->Result<mesh.Mesh,String> {
    let ok=validatePaint(batch,values)?;
    return painted(batch,values);
}
fn validatePaint(batch:Batch,values:List<Option<r.Point>>)->Result<Bool,String> {
    let plan=batch.plan;
    let p=batch.paint;
    if length(values)!=0&&length(values)!=length(plan.facets) {return Err("Expected one color per facet");}
    if !allowed(length(p.palette),256)||!foldl(p.palette,true,fn(c)=>fn(ok)=>ok&&valid(c)&&smallest(c)>=0f64&&math.largest(c)<=255f64) {
        return Err("Invalid palette");
    }
    if !is_finite(p.normalAngle+p.groupSize+p.variation)||p.normalAngle<0.02f64||p.normalAngle>r.pi()/2f64||p.groupSize<0.0001f64||p.groupSize>1e5f64||p.variation<0f64||p.variation>0.5f64 {
        return Err("Invalid grouping or variation");
    }
    if !foldl(values,true,fn(x)=>fn(ok)=>ok&&x.fold(fn(v)=>valid(v)&&smallest(v)>=0f64&&math.largest(v)<=255f64,fn(u)=>true)) {
        return Err("Expected RGB bytes");
    }
    return Ok(true);
}
fn painted(batch:Batch,values:List<Option<r.Point>>)->Result<mesh.Mesh,String> {
    let plan=batch.plan;
    let p=batch.paint;
    let names=plan.facets.map(fn(f)=>group(f,p,batch.keys));
    let colors=names.map_indexed(fn(i)=>fn(n)=>tint(n,p,values.at_or(i,None)));
    return pack(plan,names,colors);
}
fn pack(plan:Plan,names:List<String>,colors:List<r.Point>)->Result<mesh.Mesh,String> {
    let palette=core.facetPalette(colors);
    if length(palette.first)>65535 {return Err("Material budget exceeded");}
    let mats=palette.first.map(fn(i)=>material(names.at_or(i,""),colors.at_or(i,r.zero())));
    var tri:Buffer<u32>=Buffer.empty();
    for f in plan.facets {for i in f.indices {tri=tri.push(i);}}
    return Ok(mesh.Mesh{pos:geo.make(mesh.flatten(plan.vertices)),tri:tri.freeze(),tmat:palette.slots,
        mats:if length(mats)>0 {mats} else {[material("empty",r.zero())]},vcol:[],normals:[],uvs:[]});
}
pub fn toMesh(plan:Plan,p:Paint)->Result<mesh.Mesh,String> {
    let batch=facetBatch(plan,p)?;
    return resolve(batch,[]);
}
pub fn facetBatch(plan:Plan,p:Paint)->Result<Batch,String> {
    if p.grouping!="normal"&&p.grouping!="spatial"&&p.grouping!="facet" {return Err("Unknown color grouping");}
    return Ok(Batch{plan:plan,paint:p,keys:[],rows:[]});
}
pub fn voxelMesh(v:Voxels,p:Paint)->Result<mesh.Mesh,String> {
    let batch=voxelBatch(v,p)?;
    return resolve(batch,[]);
}
pub fn voxelBatch(v:Voxels,p:Paint)->Result<Batch,String> {
    if p.grouping!="normal"&&p.grouping!="block" {return Err("Grouping is block or normal");}
    var rows:Buffer<Option<Voxel>>=Buffer.empty();
    let keys=v.blocks.map(fn(row)=>blockKey(row));
    var points:Buffer<r.Point>=Buffer.empty();
    var labels:Buffer<String>=Buffer.empty();
    for face in v.faces {
        for pt in face.points {points=points.push(pt);}
        labels=labels.push(keys.at_or(face.block,""));
        let fallback=b.Block{index:r.zero(),span:r.zero(),label:r.zero(),center:r.zero(),half:r.zero()};
        rows=rows.push(Some(Voxel{block:v.blocks.at_or(face.block,fallback),face:face}));
    }
    let pts=points.freeze();
    let fs=core.compileFacets(pts,core.voxelTriangles(length(v.faces)));
    return Ok(Batch{plan:Plan{bounds:v.bounds,method:v.mode,activeCells:0,size:v.grid.size,orientation:r.zero(),vertices:pts,facets:fs,samples:v.samples,cells:v.cells},paint:p,keys:labels.freeze(),rows:rows.freeze()});
}
