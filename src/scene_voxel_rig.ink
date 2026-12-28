module Studio.SceneVoxelRig;
import "scene_voxel_surface.ink" as v;
import "portscene_blocks.ink" as blocks;
import "splat_builder.ink" as b;
import "animation_bones.ink" as bones;
import "geometry_math.ink" as g;
import "rig.ink" as r;

// p80 block poses are relative to the center of the block, not its first
// patch or the center of its axis-aligned world bounds.
record Pose {rotation:r.Matrix,scale:f64,translation:r.Point,}
pub fn identity()->Pose {return Pose{rotation:r.identity(),scale:1f64,translation:r.zero()};}
record Rig {world:b.World,batch:v.Batch,owners:List<u32>,centers:List<r.Point>,extent:bones.Extent,}
record Frame {rig:Rig,matrices:List<f32>,}
fn read(a:List<f32>,i:u32)->f64 {return f64_from_f32(a.at_or(i,0.0));}
fn vector(a:List<f32>,i:u32)->r.Point {return r.point(read(a,i),read(a,i+1),read(a,i+2));}
fn write(a:Buffer<f32>,i:u32,p:r.Point)->Buffer<f32> {
    return a.set(i,f32_from_f64(p.x)).set(i+1,f32_from_f64(p.y)).set(i+2,f32_from_f64(p.z));
}
fn copy(a:List<f32>)->Buffer<f32> {
    var out:Buffer<f32>=Buffer.empty();
    for n in a {out=out.push(n);}
    return out;
}
fn tag(a:List<f32>,i:u32,id:u32)->bones.Tag {
    return bones.Tag{flags:read(a,i+11),payload:vector(a,i+12),marker:read(a,i+15),first:f64_from_u32(id),second:0f64,weight:0f64};
}
pub fn bind(world:b.World,batch:v.Batch)->Result<Rig,String> {
    let n=length(batch.blocks);
    if !batch.closed||n==0||n>65535 {return Err("Block rigs need 1 to 65535 independent blocks");}
    let owners=blocks.blockIds(batch.blocks.map(fn(row)=>length(row.ids)));
    if batch.end>world.count||batch.first+length(owners)!=batch.end {return Err("Block range outside world");}
    let tags=bones.tags(owners.map_indexed(fn(i)=>fn(id)=>tag(world.data,16*(batch.first+i),id)));
    if !foldl(tags,true,fn(t)=>fn(ok)=>ok&&t.gpu) {return Err("Expected unbound voxel patches");}
    let members=owners.map_indexed(fn(i)=>fn(id)=>bones.Member{position:vector(world.data,16*(batch.first+i)),slot:id});
    let page=bones.accumulate(bones.Page{bounds:bones.empty_bounds(),cells:buffer_fill(n,bones.empty_cell()).freeze()},members);
    var data:Buffer<f32>=copy(world.data);
    var i:u32=batch.first*16;
    for t in tags {
        data=write(data.set(i+11,f32_from_f64(t.flags)),i+12,t.payload);
        i=i+16;
    }
    return Ok(Rig{world:b.World{..world,data:data.freeze()},batch:batch,owners:owners,extent:bones.extent(page.bounds),centers:bones.centers(page.cells)});
}
fn finite(p:r.Point)->Bool {return is_finite(p.x)&&is_finite(p.y)&&is_finite(p.z);}
fn valid(t:Pose)->Bool {
    return t.scale>=0.001f64&&t.scale<=100f64&&finite(t.rotation.x)&&finite(t.rotation.y)&&finite(t.rotation.z)&&
        finite(t.translation)&&g.largest(t.translation)<=1e6f64;
}
fn frame(a:Rig,poses:List<Pose>)->Result<Frame,String> {
    if !foldl(poses,true,fn(t)=>fn(ok)=>ok&&valid(t)) {return Err("Invalid block transform");}
    var matrices:Buffer<f32>=Buffer.empty();
    var i:u32=0;
    for block in a.batch.blocks {
        let t=poses.at_or(i,identity());
        for x in blocks.blockPose(t.rotation,t.scale,block.center,t.translation) {matrices=matrices.push(f32_from_f64(x));}
        i=i+1;
    }
    return Ok(Frame{rig:a,matrices:matrices.freeze()});
}
record Context {block:v.Block,time:f64,index:u32,}
pub fn update(a:Rig,time:f64,pose:fn(Context)->Pose)->Result<Frame,String> {
    return frame(a,a.batch.blocks.map_indexed(fn(i)=>fn(block)=>pose(Context{block:block,time:time,index:i})));
}
fn row(d:List<f32>,i:u32,m:List<f32>,j:u32)->bones.Row {
    let t=r.Transform{axes:r.axes(vector(m,j),vector(m,j+3),vector(m,j+6)),offset:vector(m,j+9)};
    return bones.Row{center:vector(d,i),low:vector(d,i+4),high:vector(d,i+8),primary:t,secondary:t,weight:0f64,flags:read(d,i+11)};
}
// A CPU view for consumers without a bone palette. Always start from rest.
pub fn posed(a:Frame)->b.World {
    let world=a.rig.world;
    let first=a.rig.batch.first;
    let rows=a.rig.owners.map_indexed(fn(i)=>fn(id)=>row(world.data,16*(first+i),a.matrices,id*12));
    var out:Buffer<f32>=copy(world.data);
    var j:u32=first*16;
    for x in bones.batch(rows,true,true) {
        out=write(write(write(out,j,x.center),j+4,x.low),j+8,x.high);
        out=write(out.set(j+11,f32_from_f64(x.flags)),j+12,x.payload);
        j=j+16;
    }
    return b.World{..world,data:out.freeze()};
}
