module Studio.VoxelSurfaceTests;
import "../src/scene_voxel_surface.ink" as v;
import "../src/scene_facets.ink" as f;
import "../src/splat_builder.ink" as b;
import "../src/rig.ink" as r;
import "../src/scene_voxel_rig.ink" as rig;

fn columns(gap:f64)->Result<v.Surface,String> {
    let grid=f.Lattice{min:r.point(-1f64,0f64,0f64),dims:r.point(2f64,2f64,1f64),origin:r.point(1f64,0f64,0f64),
        orientation:r.point(0f64,0f64,r.pi()/2f64),size:r.point(0.5f64,0.25f64,1f64)};
    let plan=f.fromMask([1,1,1,0],grid,f.Blocks{..f.blocks(),mode:"columns",gap:gap},3)?;
    return v.prepare(plan,v.appearance(),[]);
}
// ee23e527 p80 draw -> p76 -> p46 -> makeBuilder. Check packed color,
// signed covariance, and the unrounded half-edges of the polygon footprint.
fn matches(w:v.World)->Bool {
    let d=w.data.data;
    return w.data.count==24&&w.data.bg==r.point(16f64,30f64,44f64)&&w.settings.coverage=="continuous"&&
        d.at_or(0,0.0)==0.75&&d.at_or(1,0.0)== -0.45&&d.at_or(2,0.0)==0.9&&
        d.at_or(4,0.0)==0.036518219858407974&&d.at_or(6,0.0)== -0.06492127478122711&&
        d.at_or(7,0.0)==2301974.0&&d.at_or(10,0.0)==0.23083120584487915&&
        length(w.patches)==24&&w.patches.map(fn(p)=>p.object).take(1)==["voxel-surface"];
}
fn test_world_and_native_patches()->Bool {
    return columns(0.2f64).fold(fn(s)=>v.world(s,v.defaults()).fold(fn(w)=>matches(w),fn(e)=>false),fn(e)=>false);
}
fn offset(s:v.Surface)->Result<Bool,String> {
    let builder=b.iso(b.makeBuilder(3,[0]),r.zero(),1f64,b.pigment(r.zero(),1f64));
    let d=v.draw(builder,s);
    let w=b.finish(d.next);
    let groups=v.groups(d.batch,"block")?;
    return Ok(w.count==25&&d.batch.first==1&&d.batch.end==25&&d.batch.stats.samples==3&&
        groups.map(fn(g)=>g.id)==["block/-1/0/0:1/2/1","block/0/0/0:1/1/1"]&&
        groups.map(fn(g)=>g.ids.at_or(0,0))==[1,13]&&groups.map(fn(g)=>length(g.ids))==[12,12]&&
        v.groups(d.batch,"").fold(fn(a)=>false,fn(e)=>true));
}
fn test_draw_after_existing_splat()->Bool {
    return columns(0.2f64).fold(fn(s)=>offset(s).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);
}
fn joined(s:v.Surface)->Bool {
    let d=v.draw(b.makeBuilder(1,[0]),s);
    let w=b.finish(d.next);
    return w.count==d.batch.end&&w.count<24&&v.groups(d.batch,"block").fold(fn(g)=>false,fn(e)=>true);
}
fn test_open_faces_cannot_separate()->Bool {
    return columns(0f64).fold(fn(s)=>joined(s),fn(e)=>false);
}
fn turn(t:f64,i:u32)->rig.Pose {
    let rot=r.axes(r.point(0f64,-1f64,0f64),r.point(1f64,0f64,0f64),r.point(0f64,0f64,1f64));
    return if i==0 {rig.Pose{rotation:rot,scale:1.3f64,translation:r.point(t,0.1f64,0f64)}} else {rig.identity()};
}
fn checkFrame(a:rig.Frame)->Bool {
    let d=rig.posed(a).data;
    let rest=a.rig.world.data;
    return length(a.matrices)==24&&a.rig.extent.size==0.8999999761581421f64&&
        rest.at_or(11,0.0)==12.0&&rest.at_or(204,0.0)==1.0&&d.at_or(11,1.0)==0.0&&
        d.at_or(0,0.0)==1.2599999904632568&&d.at_or(1,0.0)== -0.15000003576278687&&d.at_or(2,0.0)==1.0199998617172241&&
        d.at_or(8,0.0)==0.061715785413980484&&d.at_or(9,0.0)== -0.10971694439649582&&
        d.at_or(10,0.0)==0.3901047110557556&&d.at_or(192,0.0)==rest.at_or(192,1.0);
}
fn pose(a:rig.Rig)->Bool {
    return rig.update(a,0.25f64,fn(q)=>turn(q.time,q.index)).fold(fn(frame)=>checkFrame(frame),fn(e)=>false);
}
fn reject(a:rig.Rig)->Bool {
    return rig.update(a,0f64,fn(q)=>rig.Pose{..rig.identity(),scale:0f64}).fold(fn(frame)=>false,fn(e)=>true);
}
fn binding()->Result<Bool,String> {
    let surface=columns(0.2f64)?;
    let w=v.world(surface,v.defaults())?;
    let a=rig.bind(w.data,w.batch)?;
    return Ok(pose(a)&&reject(a));
}
fn test_bind_and_pose_about_block_center()->Bool {return binding().fold(fn(ok)=>ok,fn(e)=>false);}
record Family {group:v.Group,layer:u32,}
fn colored(plan:f.Voxels)->Result<v.Surface,String> {
    let style=v.Appearance{..v.appearance(),opacity:0.6f64,emissive:true,paint:f.Paint{..f.paint(),grouping:"block"}};
    return v.colored(plan,style,fn(x)=>r.point(x.block.center.x*100f64,f64_from_u32(x.face.block)*40f64,45f64));
}
fn layers(batch:v.Batch)->Bool {
    let groups=v.configured<Family>(batch,"test",fn(g)=>Family{group:g,layer:9});
    return groups.fold(fn(rows)=>rows.map(fn(row)=>row.layer)==[9,9]&&rows.map(fn(row)=>row.group.id)==["test/-1/0/0:1/2/1","test/0/0/0:1/1/1"],fn(e)=>false);
}
fn custom()->Result<Bool,String> {
    let s=columns(0.2f64)?;
    let surface=colored(s.plan)?;
    let w=v.world(surface,v.defaults())?;
    let d=w.data.data;
    return Ok(d.at_or(3,0.0)==0.6&&d.at_or(7,0.0)==2949195.0&&d.at_or(11,0.0)==32.0&&d.at_or(199,0.0)==2959448.0&&layers(w.batch));
}
fn test_custom_material_and_group_options()->Bool {return custom()==Ok(true);}
