module Studio.SculptPreviewTests;
import "../src/rig.ink" as r;
import "../src/geometry_voxels.ink" as v;
import "../src/sculpt_capture.ink" as s;
import "../src/sculpt_transform.ink" as tr;
import "../src/splat_builder.ink" as b;
import "../src/rig_bake.ink" as rig;

// ee23e527 kc-data.affineSolidSpace using p01-procedural-surfaces
// distanceScale, then makeSculpt(makeBuilder(8187)).transformSolids.
fn near(a:f64,x:f64)->Bool {return a>x-1e-12f64 && a<x+1e-12f64;}
fn pose()->r.Transform {
    let axes=r.axes(r.point(-1.5f64,0.25f64,0f64),r.point(0f64,0.75f64,0f64),r.point(0f64,0f64,1f64));
    return r.Transform{axes:axes,offset:r.point(1f64,2f64,3f64)};
}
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
fn transformed(hard:Bool,res:f64)->s.Recipe {
    let a=block(hard,res).fold(fn(batch)=>batch.next,fn(e)=>empty());
    return tr.affine(pose()).fold(fn(t)=>tr.apply(a,tr.start(empty()),t),fn(e)=>empty());
}
fn test_affine_hard_surface_bounds_and_height()->Bool {
    let a=transformed(true,0.23f64);
    let p=s.ready(s.resume(a),8187);
    let rows=s.preview(a).points;
    let first=rows.at_or(0,[]);
    let last=rows.at_or(1,[]);
    let size=tr.bounds(a).fold(fn(q)=>near(q.min.x,0.5744561121758899f64)&&near(q.max.y,2.52554388782411f64),fn(u)=>false);
    return size && length(first)==20 && length(last)==20 &&
        near(first.at_or(0,r.zero()).x,1.3725f64)&&near(last.at_or(19,r.zero()).z,2.86f64) &&
        near(s.distance(p,r.point(1.025f64,2.075f64,3f64)),-0.09721111047611758f64)&&
        near(s.heightAt(p,1f64,3f64,3f64,0f64),2.1827811159953585f64);
}
fn test_affine_soft_reach_and_inverse()->Bool {
    let a=transformed(false,0.23f64);
    let p=s.ready(s.resume(a),8187);
    let shape=a.solids.map(fn(row)=>near(row.reach,0.14230249470757733f64)&&near(row.part.geometry.bound,0.38729833462074237f64));
    let q=r.point(1.175f64,2.075f64,3f64);
    return shape==[true,true] && a.solids.map(fn(row)=>near(s.sourceLocal(row,q).x,-0.1f64))==[true,true] &&
        near(s.distance(p,r.point(1.025f64,2.075f64,3f64)),-0.045133729863911794f64) &&
        near(s.heightAt(p,1f64,3f64,3f64,0f64),2.1388076953559274f64);
}
fn test_affine_preview_checkpoint_then_capture()->Bool {
    let a=transformed(false,0.37f64);
    let preview=s.preview(a);
    let restored=s.resume(preview.next);
    let result=s.bake(restored,b.makeBuilder(8187,[0,1,2,3]));
    let q=preview.points.at_or(1,[]).at_or(0,r.zero());
    return near(q.x,0.7333796769501081f64)&&near(q.y,2.1001390308503245f64) && length(result.points)==10 &&
        result.points.map(fn(p)=>p.joints.x==2 && p.center==vec3(1.2559550181033803,2.080071388146356,2.9964828725832167)).at_or(0,false) &&
        result.points.map(fn(p)=>p.joints.x==3 && p.center==vec3(0.82813898401638,2.057067727518977,2.94703700598969)).at_or(9,false);
}
