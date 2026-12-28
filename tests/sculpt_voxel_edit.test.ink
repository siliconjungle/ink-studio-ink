module Studio.SculptVoxelEditTests;
import "../src/rig.ink" as r;
import "../src/geometry_voxels.ink" as v;
import "../src/sculpt_capture.ink" as s;
import "../src/rig_bake.ink" as rig;

fn near(a:f64,x:f64)->Bool {return a>x-1e-12f64 && a<x+1e-12f64;}
fn tag(i:u32)->rig.Binding {
    return rig.Binding{joints:vec2(i,0),blend:None,palette:vec4(i,i,i,0),tones:3,bias:0f64,alpha:1.0,eye:false};
}
fn empty()->s.Recipe {return s.retain(s.Sculpt{..s.makeSculpt(),res:0.1f64});}
fn block(hard:Bool,res:f64)->Result<s.VoxelBatch,u32> {
    let grid=v.parse([v.Layer{rows:[[97,98]],copies:1}],[97,98],false,0);
    let opts=s.VoxelOptions{..s.cells(r.point(0.2f64,0.2f64,0.2f64)),hard:hard,rounding:0.2f64};
    let brush=s.brush(s.Options{..s.defaults(),spacing:res});
    return s.stampVoxels(empty(),grid,[Some(tag(2)),Some(tag(3))],opts,brush);
}
fn edited(a:s.Recipe)->Bool {
    let p=s.ready(s.resume(a),8187);
    let preview=s.preview(a);
    let second=preview.points.at_or(1,[]);
    return length(preview.points.at_or(0,[]))==0 && length(second)==24 &&
        near(second.at_or(0,r.zero()).y,0.045521228029635374f64)&&near(second.at_or(23,r.zero()).x,0.11599296331451879f64)&&
        near(s.distance(p,r.point(-0.1f64,0.1f64,0f64)),0.131875f64)&&near(s.distance(p,r.point(0.1f64,0.1f64,0f64)),-0.00875f64);
}
fn partialPreview(batch:s.VoxelBatch)->Bool {
    let preview=s.previewRange(batch.next,1,1);
    let first=preview.points.at_or(0,[]).at_or(0,r.zero());
    let edit=s.setVoxel(preview.next,batch.id,0,0,0,0);
    let original=s.preview(batch.next);
    return near(first.y,0.06086078341391905f64) && edit.fold(fn(a)=>edited(a),fn(e)=>false) &&
        length(original.points.at_or(0,[]))==20 && near(original.points.at_or(0,[]).at_or(0,r.zero()).y,first.y);
}
fn test_selected_letter_then_edit_grid_keeps_snapshot()->Bool {
    return block(false,0.1f64).fold(fn(batch)=>partialPreview(batch),fn(e)=>false);
}
// ee23e527 kl-vox creates a fresh generator per invocation. Interleave
// two models and restore while each has consumed just its first 20 draws.
fn interleave(a:s.Recipe)->Bool {
    let first=s.previewRange(a,1,2);
    let saved=s.retain(s.resume(first.next));
    let left=s.previewRange(saved,0,1);
    let right=s.previewRange(left.next,3,1);
    let final=s.preview(right.next);
    let initial=first.points.map(fn(pts)=>near(pts.at_or(0,r.zero()).y,0.06086078341391905f64));
    let pair=left.points.concat(right.points).map(fn(pts)=>near(pts.at_or(0,r.zero()).z,-0.02385942337050076f64));
    let third=final.points.map(fn(pts)=>near(pts.at_or(0,r.zero()).y,0.049162789599114465f64));
    return initial==[true,true]&&pair==[true,true]&&third==[true,false,true,false]&&
        near(first.points.at_or(1,[]).at_or(0,r.zero()).x,1.8f64);
}
fn test_interleaved_stamps_resume_independent_jitter()->Bool {
    let a=block(false,0.1f64).fold(fn(batch)=>batch.next,fn(e)=>empty());
    let grid=v.parse([v.Layer{rows:[[97,98]],copies:1}],[97,98],false,0);
    let opts=s.VoxelOptions{..s.cells(r.point(0.2f64,0.2f64,0.2f64)),origin:r.point(2f64,0f64,0f64)};
    let result=s.stampVoxels(a,grid,[Some(tag(2)),Some(tag(3))],opts,s.brush(s.defaults()));
    return result.fold(fn(batch)=>interleave(batch.next),fn(e)=>false);
}
fn test_rejected_voxel_operation_retains_the_prior_recipe()->Bool {
    let a=block(false,0.1f64).fold(fn(batch)=>batch.next,fn(e)=>empty());
    let invalid=v.parse([v.Layer{rows:[[97,63]],copies:1}],[97],false,0);
    let stamp=s.stampVoxels(a,invalid,[Some(tag(2))],s.cells(r.point(1f64,1f64,1f64)),s.brush(s.defaults()));
    let bad=s.setVoxel(a,0,2,0,0,0);
    return stamp.fold(fn(v0)=>false,fn(code)=>code==64) && bad.fold(fn(z)=>false,fn(e)=>e=="Voxel outside grid") &&
        length(s.preview(a).points.at_or(0,[]))==20;
}
