module Studio.SceneVoxelSurface;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "scene_facets.ink" as f;
import "portscene_blocks.ink" as blocks;
import "portscene_core.ink" as c;
import "scene_mesh.ink" as mesh;
import "scene_world.ink" as scene;
import "scene_trace.ink" as trace;
import "splat_builder.ink" as b;

// p80 uses block labels for palette selection and gives each quad two
// successive patch IDs. Prepare before consuming the destination builder.
record Appearance {
    paint:f.Paint,light:r.Point,ambient:f64,steps:u32,emissive:Bool,
    object:String,material:String,opacity:f64,
}
pub fn appearance()->Appearance {
    return Appearance{paint:f.Paint{..f.paint(),grouping:"block",variation:0.06f64},light:r.point(-0.5f64,0.8f64,0.45f64),
        ambient:0.3f64,steps:6,emissive:false,object:"voxel-surface",material:"block-surface",opacity:1f64};
}
record Surface {plan:f.Voxels,patches:List<scene.Patch>,opacity:f64,}
record Block {id:String,center:r.Point,half:r.Point,ids:List<u32>,}
record Stats {cells:u32,samples:u32,blocks:u32,faces:u32,splats:u32,}
record Batch {first:u32,end:u32,ids:List<u32>,blocks:List<Block>,closed:Bool,stats:Stats,}
record Drawing {next:b.Builder,batch:Batch,patches:List<scene.Patch>,}
record Group {id:String,ids:List<u32>,}
fn patch(obj:scene.Object,batch:f.Batch,x:c.Facet,o:Appearance,base:Option<r.Point>)->scene.Patch {
    let group=f.group(x,o.paint,batch.keys);
    let h=f.hash(group,o.paint.seed);
    let palette=o.paint.palette;
    let rgb=base.fold(fn(v)=>v,fn(u)=>palette.at_or(rem_or(h,length(palette),0),r.zero()));
    let color=c.facetTint(x.normal,o.light,o.ambient,f64_from_u32(o.steps),o.emissive,o.paint.variation,h,rgb);
    let pts=batch.plan.vertices;
    let a=pts.at_or(x.indices.at_or(0,0),r.zero());
    let u=r.scale(r.sub(pts.at_or(x.indices.at_or(1,0),r.zero()),a),0.5f64);
    let w=r.scale(r.sub(pts.at_or(x.indices.at_or(2,0),r.zero()),a),0.5f64);
    return scene.carrier(obj,x,u,w,a,color,g.divide(rgb,255f64));
}
pub fn prepare(v:f.Voxels,o:Appearance,colors:List<Option<r.Point>>)->Result<Surface,String> {
    let batch=f.voxelBatch(v,o.paint)?;
    return patches(v,o,batch,colors);
}
fn patches(v:f.Voxels,o:Appearance,batch:f.Batch,colors:List<Option<r.Point>>)->Result<Surface,String> {
    let checked=f.validatePaint(batch,colors)?;
    if !(o.opacity>=0.001f64&&o.opacity<=4f64&&o.ambient>=0f64&&o.ambient<=1f64&&o.steps>=1&&o.steps<=64&&
        f.valid(o.light)&&g.len(o.light)>=1e-12f64) {return Err("Invalid patch opacity or lighting");}
    let style=Appearance{..o,light:g.unit(o.light)};
    // Keep the original binary64 plan coordinates through patch conversion.
    let settings=scene.Settings{id:o.object,material:o.material,resolution:0f64,cells:0,thickness:None,emissive:o.emissive,facets:true};
    let obj=scene.Object{settings:settings,mesh:mesh.make([],[],[],[],[])};
    let patches=batch.plan.facets.map(fn(x)=>patch(obj,batch,x,style,colors.at_or(x.id,None)));
    return Ok(Surface{plan:v,patches:patches,opacity:o.opacity});
}
// Invoke the user's color operation for both triangles of each face.
pub fn colored(v:f.Voxels,o:Appearance,color:fn(f.Voxel)->r.Point)->Result<Surface,String> {
    let batch=f.voxelBatch(v,o.paint)?;
    let values=batch.plan.facets.map(fn(x)=>batch.rows.at_or(quot_or(x.id,2,0),None).map(fn(voxel)=>color(voxel)));
    return patches(v,o,batch,values);
}
fn block(x:blocks.Block,range:blocks.Range)->Block {
    return Block{id:f.blockKey(x),center:x.center,half:x.half,ids:blocks.ids(range.first,range.count)};
}
fn ranges(v:f.Voxels,first:u32)->Batch {
    let stats=Stats{cells:v.cells,samples:v.samples,blocks:length(v.blocks),faces:length(v.faces),splats:v.splats};
    let spans=blocks.ranges(stats.blocks,v.faces.map(fn(row)=>row.block),first);
    let rows=v.blocks.map_indexed(fn(i)=>fn(x)=>block(x,spans.at_or(i,blocks.Range{first:first,count:0})));
    return Batch{first:first,end:first+v.splats,ids:blocks.ids(first,v.splats),blocks:rows,closed:v.grid.closed||v.grid.gap>0f64,stats:stats};
}
pub fn draw(builder:b.Builder,s:Surface)->Drawing {
    let batch=ranges(s.plan,builder.count);
    var out:b.Builder=builder;
    for x in s.patches {
        let color=b.pigment(x.color,s.opacity);
        let p=b.Paint{..color,flags:if x.emissive {32} else {0}};
        out=b.dab(out,x.center,x.normal,x.tangent,x.along,x.across,0.00001f64,p);
    }
    return Drawing{next:out,batch:batch,patches:s.patches};
}
fn units(byte:u32)->u32 {
    return if byte<128 {1} else {if byte<192 {0} else {if byte>=240 {2} else {1}}};
}
pub fn groups(batch:Batch,prefix:String)->Result<List<Group>,String> {
    if !batch.closed {return Err("Independent blocks require closed faces or a gap");}
    let n:u32=repeat_until(string_byte_len(prefix),0,fn(k)=>k>60,fn(i)=>fn(k)=>k+units(string_byte_at(prefix,i).fold(fn(v)=>v,fn(u)=>0)));
    if n==0||n>60 {return Err("Invalid block group prefix");}
    let path=string_concat(prefix,"/");
    return Ok(batch.blocks.filter(fn(row)=>length(row.ids)>0).map(fn(row)=>Group{id:string_concat(path,row.id),ids:row.ids}));
}
// Keep user metadata separate from generated identity and membership.
pub fn configured<T>(batch:Batch,prefix:String,attach:fn(Group)->T)->Result<List<T>,String> {
    let rows=groups(batch,prefix)?;
    return Ok(rows.map(fn(row)=>attach(row)));
}
record Settings {background:u32,camera:Option<trace.Camera>,radius:f64,dither:f64,fogColor:u32,fogStart:f64,fogMax:f64,
    pixelSize:f64,clean:f64,coverage:String,}
pub fn defaults()->Settings {
    return Settings{background:1056300,camera:None,radius:100f64,dither:0f64,fogColor:0,fogStart:1f64,fogMax:0f64,
        pixelSize:1f64,clean:1f64,coverage:"continuous"};
}
record World {data:b.World,batch:Batch,patches:List<scene.Patch>,settings:Settings,}
pub fn world(s:Surface,o:Settings)->Result<World,String> {
    if o.background>16777215 {return Err("Expected RGB background");}
    let d=draw(b.makeBuilder(1,[o.background,16777215]),s);
    return Ok(World{data:b.finish(d.next),batch:d.batch,patches:d.patches,settings:o});
}
