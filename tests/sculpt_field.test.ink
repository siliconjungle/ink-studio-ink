module Studio.SculptFieldTests;
import "../src/rig.ink" as r;
import "../src/geometry_sdf.ink" as sdf;
import "../src/geometry_voxels.ink" as v;
import "../src/sculpt_capture.ink" as s;
import "../src/splat_builder.ink" as b;
import "../src/rig_bake.ink" as rig;

// ee23e527 sculpt.js makeSculpt(makeBuilder(8187)).
fn begin()->s.Sculpt {return s.Sculpt{..s.makeSculpt(),res:0.1f64};}
fn near(a:f64,x:f64)->Bool {return a>x-1e-12f64 && a<x+1e-12f64;}
fn group()->s.Prepared {
    let group=s.grp(begin(),0.12f64);
    let brush=s.brush(group.options);
    let a=s.box(group.next,r.zero(),None,r.point(0.3f64,0.2f64,0.1f64),0.03f64,None,brush);
    let t=s.torus(a,r.point(0.2f64,0f64,0f64),None,0.18f64,0.06f64,None,brush);
    let cut=s.ball(t,r.zero(),None,r.point(0.08f64,0.08f64,0.08f64),None,s.brush(s.Options{..s.defaults(),negative:true}));
    let z=s.ball(cut,r.point(0f64,3f64,0f64),None,r.point(0.1f64,0.1f64,0.1f64),None,s.brush(s.Options{..s.defaults(),ghost:true}));
    return s.ready(z,8187);
}
fn test_group_cut_ghost_and_height_sentinels()->Bool {
    let a=group();
    return a.recipe.solids.map(fn(row)=>row.part.group)==[1,1] && a.recipe.nextGroup==4 &&
        s.field(a,r.zero()).cut==1 && s.distance(a,r.zero())==0.08f64 && near(s.distance(a,r.point(0.2f64,0f64,0f64)),-0.1f64) &&
        near(s.heightAt(a,0f64,0f64,1f64,0f64),0.208f64) &&
        s.heightAt(a,0.12f64,0f64,0f64,6f64)==1e9f64 && s.heightAt(a,10f64,0f64,5f64,6f64)== -1e9f64 &&
        s.modelBounds(a.recipe,0.05f64).fold(fn(bounds)=>near(bounds.min.x,-0.5441657386773942f64) &&
            near(bounds.max.x,0.61f64)&&near(bounds.max.y,0.5441657386773942f64),fn(e)=>false);
}
fn test_rock_noise_and_conservative_far_skip()->Bool {
    let a=s.ready(s.stone(begin(),r.zero(),0.2f64,None,s.defaults()),8187);
    return near(s.distance(a,r.zero()),-0.19119022937577967f64) &&
        near(s.heightAt(a,0f64,0f64,2f64,0f64),0.18463190013225744f64) &&
        a.recipe.solids.map(fn(p)=>near(s.psd(a,p,r.point(1f64,0f64,0f64)),0.686f64) && near(p.part.geometry.bound,0.314f64))==[true];
}
fn test_palette_clamps_and_empty_bounds()->Bool {
    return s.pick([2,3,4],1f64)==Some(4) && s.pick([2,3,4],-1f64)==Some(2) && s.pick([2,3,4],0.5f64)==Some(3) &&
        s.pick([],0f64)==None && s.modelBounds(s.retain(begin()),0f64).fold(fn(bounds)=>false,fn(e)=>true);
}
fn tag(i:u32)->rig.Binding {
    return rig.Binding{joints:vec2(i,0),blend:None,palette:vec4(i,i,i,0),tones:3,bias:0f64,alpha:1.0,eye:false};
}
fn block(hard:Bool)->s.Sculpt {
    let grid=v.parse([v.Layer{rows:[[97,98]],copies:1}],[97,98],false,0);
    let options=s.VoxelOptions{..s.cells(r.point(0.2f64,0.2f64,0.2f64)),hard:hard,rounding:0.2f64};
    return s.vox(begin(),grid,[Some(tag(2)),Some(tag(3))],options,s.brush(s.defaults()));
}
fn points(p:s.Stamp)->List<r.Point> {return sdf.samples(p.part.geometry,p.part.spacing);}
fn test_vox_hard_support_and_hidden_faces()->Bool {
    let a=s.ready(block(true),8187);
    return a.recipe.solids.map(fn(p)=>length(points(p)))==[20,20] &&
        a.recipe.solids.map(fn(p)=>near(p.part.geometry.bound,0.2849489742783178f64)&&p.reach==0f64)==[true,true] &&
        near(s.distance(a,r.point(0f64,0.1f64,0f64)),-0.14f64) &&
        near(s.heightAt(a,0.1f64,0f64,3f64,0f64),0.24960000000000004f64);
}
fn test_vox_soft_continues_jitter_across_materials()->Bool {
    let a=s.ready(block(false),8187);
    let samples=a.recipe.solids.map(fn(p)=>points(p).at_or(0,r.zero()));
    return samples==[r.point(-0.2f64,0.06086078341391905f64,-0.06366299628217845f64),
        r.point(0.2f64,0.045521228029635374f64,-0.02385942337050076f64)] &&
        near(s.distance(a,r.point(0f64,0.1f64,0f64)),-0.065f64) &&
        near(s.heightAt(a,0.1f64,0f64,3f64,0f64),0.17911931250000002f64);
}
fn test_vox_soft_reach_bakes_bound_materials()->Bool {
    let result=s.bake(block(false),b.makeBuilder(8187,[0,1,2,3]));
    // Direct bake, without advancing the shared scatter seed via preview.
    return length(result.points)==40 &&
        result.points.map(fn(p)=>p.joints.x==2 && p.center==vec3(-0.13979217829770046,0.07651677768844115,-0.03502153351945795)).at_or(0,false) &&
        result.points.map(fn(p)=>p.joints.x==3 && p.center==vec3(0.12922310453466807,0.1214230073539595,-0.051273385029751394)).at_or(39,false);
}
fn test_whole_tube_keeps_covered_samples_inside_lathe()->Bool {
    let o=s.brush(s.defaults());
    let a=s.lathe(begin(),r.zero(),None,0.3f64,0.1f64,0.05f64,0.2f64,None,o);
    let z=s.tube(a,[r.point(0f64,0.2f64,0f64),r.zero()],0.05f64,0.04f64,Some(tag(3)),s.Brush{..o,whole:true});
    return checkTube(s.ready(z,8187));
}
fn checkTube(p:s.Prepared)->Bool {
    let q=r.point(0f64,0.15f64,0f64);
    let rows=p.recipe.solids.filter(fn(part)=>part.whole).map(fn(part)=>s.surfaces(p,part,false));
    let visible=rows.at_or(0,[]);
    return near(s.distance(p,q),-0.06f64) && length(visible)==13 &&
        visible.map(fn(row)=>near(row.position.x,0.0475f64)&&near(row.normal.z,0.12325988327462378f64)&&row.occlusion==1f64).at_or(0,false) &&
        visible.map(fn(row)=>near(row.position.z,-0.029700083392126486f64)).at_or(12,false);
}
fn test_vox_hard_override_captures_only_exposed_faces()->Bool {
    let grid=v.parse([v.Layer{rows:[[97,98]],copies:1}],[97,98],false,0);
    let options=s.VoxelOptions{..s.cells(r.point(0.2f64,0.2f64,0.2f64)),hard:true,rounding:0.2f64};
    let brush=s.brush(s.Options{..s.defaults(),spacing:0.21f64});
    let sculpt=s.vox(begin(),grid,[Some(tag(2)),Some(tag(3))],options,brush);
    let result=s.bake(sculpt,b.makeBuilder(8187,[0,1,2,3]));
    return length(result.points)==10 &&
        result.points.map(fn(p)=>p.joints.x==2 && p.center==vec3(-0.24,0.1,0.0)).at_or(0,false) &&
        result.points.map(fn(p)=>p.joints.x==3 && p.center==vec3(0.1,0.1,-0.14)).at_or(9,false);
}
fn test_vox_front_trim_mirror_and_size_override()->Bool {
    let grid=v.parse([v.Layer{rows:[[97,46,32,32],[32,98,9]],copies:2},v.Layer{rows:[[98]],copies:1}],[97,98],true,2);
    let cell:Option<r.Point>=Some(r.point(0.2f64,0.1f64,0.4f64));
    let override:Option<r.Point>=Some(r.point(0.5f64,0.5f64,0.5f64));
    let invalid=v.parse([v.Layer{rows:[[63]],copies:1}],[97],false,0);
    return grid.values==[0,0,0,2,1,1,0,2,2,0,0,0,0,0,0,0,1,1] &&
        v.size(grid,cell,None).fold(fn(q)=>q==r.point(0.6000000000000001f64,0.2f64,1.2000000000000002f64),fn(e)=>false) &&
        v.size(grid,cell,override).fold(fn(q)=>q==r.point(1.5f64,1f64,1.5f64),fn(e)=>false) &&
        v.size(invalid,None,None).fold(fn(q)=>false,fn(e)=>e==64);
}
fn test_surfaceAt_cuts_own_material_and_ghost_is_excluded()->Bool {
    let o=s.defaults();
    let a=s.ball(begin(),r.zero(),None,r.point(0.3f64,0.3f64,0.3f64),Some(tag(2)),s.brush(o));
    let cut=s.ball(a,r.zero(),None,r.point(0.1f64,0.1f64,0.1f64),Some(tag(3)),s.brush(s.Options{..o,negative:true}));
    let ghost=s.ball(cut,r.zero(),None,r.point(0.15f64,0.15f64,0.15f64),Some(tag(3)),s.brush(s.Options{..o,ghost:true}));
    let p=s.ready(ghost,8187);
    let center=s.surfaceAt(p,r.zero());
    let edge=s.surfaceAt(p,r.point(0.25f64,0f64,0f64));
    let far=s.surfaceAt(p,r.point(10f64,0f64,0f64));
    return s.solidCount(p.recipe)==2 && center.hit.distance==0.1f64 && center.binding==Some(tag(3)) &&
        near(edge.hit.distance,-0.05f64)&&edge.binding==Some(tag(2)) && far.hit.distance==1f64&&far.binding==None;
}
fn test_takeSolids_only_rewinds_positives_and_hold_advances_group()->Bool {
    let o=s.defaults();
    let a=s.ball(begin(),r.zero(),None,r.point(0.3f64,0.3f64,0.3f64),Some(tag(2)),s.brush(o));
    let first=s.retain(a);
    let rock=s.rock(s.resume(first),r.point(1f64,0f64,0f64),None,r.point(0.2f64,0.3f64,0.1f64),Some(tag(2)),o);
    let shape=sdf.ball(r.zero(),None,r.point(0.1f64,0.1f64,0.1f64));
    let cut=s.add(rock,shape,Some(tag(3)),s.Options{..o,negative:true});
    let ghost=s.add(cut,shape,Some(tag(3)),s.Options{..o,ghost:true});
    return taken(s.takeSolids(length(first.solids),s.retain(ghost)));
}
fn taken(a:s.Taken)->Bool {
    let h=s.hold(s.resume(a.next),sdf.ball(r.zero(),None,r.point(0.5f64,0.5f64,0.5f64)),Some(tag(2)),s.brush(s.defaults()));
    let result=s.retain(h.next);
    return s.solidCount(result)==2 && length(result.ghosts)==1 && h.stamp.part.group==5 && result.nextGroup==6 &&
        a.parts.map(fn(p)=>p.part.group==2&&near(p.bump,0.126f64)&&near(p.part.geometry.bound,0.426f64))==[true] &&
        s.modelBounds(result,0f64).fold(fn(q)=>q.max.x==0.3f64,fn(e)=>false);
}
fn test_bake_retains_openings_across_new_solid_sets()->Bool {
    let o=s.Options{..s.defaults(),spacing:0.3f64};
    let body=s.ball(begin(),r.zero(),None,r.point(0.3f64,0.3f64,0.3f64),Some(tag(2)),s.brush(o));
    let a=s.ready(s.ball(body,r.zero(),None,r.point(0.1f64,0.1f64,0.1f64),Some(tag(3)),s.brush(s.Options{..o,negative:true})),8187);
    let captured=s.bakePrepared(a,b.makeBuilder(8187,[0,1,2,3]));
    let clean=s.retain(captured.next);
    let fresh=s.ball(s.resume(clean),r.zero(),None,r.point(0.5f64,0.5f64,0.5f64),Some(tag(2)),s.brush(o));
    let next=s.ready(fresh,8187);
    let hit=s.surfaceAt(next,r.zero());
    return s.solidCount(clean)==0 && s.solidCount(next.recipe)==1 && near(s.heightAt(a,0f64,0f64,1f64,0f64),0.307f64) &&
        hit.binding==Some(tag(3)) && hit.hit.distance==0.1f64 && near(s.distance(next,r.point(0.2f64,0f64,0f64)),-0.1f64);
}
