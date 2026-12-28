module Studio.SplatInteractionTests;
import "../src/splat_interaction.ink" as interaction;
import "../src/splats_lod.ink" as lod;
import "../src/render_shadow_art.ink" as targets;
import "../src/rig.ink" as rig;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83. These expected indices,
// links, quantized scales and restored memberships come from the actual
// kit/l4-splat-interaction.js with material-pixel-style.js.
fn cloud(xs:List<f64>)->interaction.World {
    var data:Buffer<f32>=buffer_fill(16*length(xs),0.0);
    var i:u32=0;
    for x in xs {
        data=data.set(i,f32_from_f64(x)).set(i+3,1.0).set(i+4,0.0002).set(i+8,0.0002).set(i+10,0.0002);
        i=i+16;
    }
    return interaction.world(length(xs),data.freeze());
}
fn plan(w:interaction.World,cell:f64,keep:List<targets.Label>)->interaction.Detail {
    let empty=interaction.Detail{cell:0f64,plan:lod.compile([],1f64)};
    return interaction.compile(w,cell,keep).fold(fn(v)=>v.fold(fn(d)=>d,fn(unit)=>empty),fn(e)=>empty);
}
fn one(length0:u32,index:u32,v:f32)->List<f32> {
    let a:Buffer<f32>=buffer_fill(length0,0.0);
    return a.set(index,v).freeze();
}
fn ids(length0:u32,index:u32,v:u32)->List<u32> {
    let a:Buffer<u32>=buffer_fill(length0,0);
    return a.set(index,v).freeze();
}

// Original eleven wall and ground samples, tests/splat-interaction-detail.test.js.
fn wall()->interaction.World {
    let a:Buffer<f64>=buffer_fill(11,0f64);
    let w=cloud(a.freeze().map_indexed(fn(i)=>fn(v)=>0.02f64+0.02f64*f64_from_u32(i)));
    let data=buffer(w.data).set(99,0.75).set(123,11.0);
    var normals:Buffer<f32>=buffer_fill(33,0.0);
    for i in 0..11 {normals=normals.set(i*3+1,1.0);}
    let span=interaction.Range{start:10f64,end:Some(11f64),bias:0.15f64};
    return interaction.World{..w,data:data.freeze(),objectSlots:Some(ids(11,4,1)),materialSlots:Some(ids(11,5,2)),
        ownerIds:Some([targets.Label.Text("wall"),targets.Label.Text("ground")]),
        surfaceNormals:Some(normals.set(10,-1.0).freeze()),fine:one(132,107,1.0),back:[9],sortRanges:[span]};
}
fn test_pinned_wall_surface_and_exceptions()->Bool {
    let d=plan(wall(),0.25f64,[]);
    return d.cell==0.25f64 && d.plan.indices==[1,3,4,5,6,7,8,9,10] &&
        d.plan.representative==[1,1,1,3,4,5,6,7,8,9,10] &&
        d.plan.next==[-1f64,2f64,0f64,-1f64,-1f64,-1f64,-1f64,-1f64,-1f64,-1f64,-1f64] &&
        d.plan.scale==[0f64,3f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64,0f64];
}
fn test_restore_excludes_the_hidden_wall_member_and_keeps_full_residency()->Bool {
    let w=wall();
    let d=plan(w,0.25f64,[]);
    let restored=interaction.restore(d,[2],[0],fn(i)=>i==0);
    let locked=plan(w,0.25f64,[targets.Label.Text("wall")]);
    return restored.representatives==[1] && restored.extras==[2] &&
        locked.plan.indices==[0,1,2,3,4,5,6,7,8,9,10] && w==wall();
}
fn spread()->interaction.Detail {
    return plan(cloud([-0.99f64,-0.8f64,-0.6f64,0.01f64,0.11f64,0.21f64,0.25f64,1.1f64,1.2f64,1.3f64,2.1f64]),1f64,[]);
}
fn test_spread_cap_and_signed_voxels_match_the_original_link_order()->Bool {
    let a=spread().plan;
    return a.indices==[1,4,8,10] && a.representative==[1,1,1,4,4,4,4,8,8,8,10] &&
        a.next==[-1f64,2f64,0f64,-1f64,6f64,3f64,5f64,-1f64,9f64,7f64,-1f64] &&
        a.scale==[0f64,31f64,0f64,0f64,31f64,0f64,0f64,0f64,31f64,0f64,0f64];
}
fn test_edited_then_hidden_groups_restore_in_selection_order()->Bool {
    let d=spread();
    let rows=interaction.restore(d,[6,7,5,8,10],[0,3,0,9],fn(i)=>i==0 || i==7);
    return rows.representatives==[4,8,1] && rows.extras==[2,3,5,6,9] &&
        lod.visit(d.plan.next,rows.representatives)==[6,5,3,9,7,2,0];
}
fn test_legacy_edits_use_the_same_sparse_restore()->Bool {
    let d=spread();
    let a=interaction.restore(d,[10,2,6,4,1,99],[],fn(i)=>false);
    let b=lod.restore(d.plan.representative,d.plan.next,[10f64,2f64,6f64,4f64,1f64,99f64,-1f64,9.5f64]);
    return a==b && b.representatives==[1,4] && b.extras==[0,2,3,5,6];
}

fn decorated()->interaction.World {
    let points:Buffer<f64>=buffer_fill(14,0.1f64);
    let w=cloud(points.freeze());
    let styles:Buffer<f32>=buffer_fill(56,0.0);
    let sorted=interaction.Range{start: -3f64,end:Some(-1f64),bias: -1f64};
    let still=interaction.Range{start:9f64,end:Some(11f64),bias:0f64};
    return interaction.World{..w,metadata:targets.Metadata{..targets.unnamed(),targetIds:ids(14,2,8)},
        surfaceData:one(112,24,13.0),materialAlbedo:ids(14,4,12277558),
        materialPixelStyles:styles.set(20,37.0).set(25,2048.0).freeze(),
        footprints:ids(14,7,1),engraving:ids(14,8,1),sortRanges:[sorted,still],back:[13]};
}
fn test_footprints_engraving_pixel_pair_and_sort_bias_stay_individual()->Bool {
    let d=plan(decorated(),0.25f64,[]);
    return d.plan.indices==[0,2,3,4,5,6,7,8,11,12,13] &&
        d.plan.representative==[0,0,2,3,4,5,6,7,8,0,0,11,12,13] &&
        lod.visit(d.plan.next,[0])==[10,9,1];
}
fn original()->interaction.World {
    let w=cloud([0.1f64,0.12f64,0.13f64,0.15f64,0.159f64,0.17f64]);
    let names=[targets.Label.Text("root"),targets.Label.Text("stem"),targets.Label.Id(7f64)];
    let t=targets.Metadata{..targets.unnamed(),objects:names,objectIds:[1,1,2,2,0,0],materialIds:[0,0,0,0,8,0]};
    return interaction.World{..w,metadata:t,normals:one(18,7,-1.0)};
}
fn test_empty_sidecars_override_metadata_and_typed_owner_names()->Bool {
    let w=original();
    let a=plan(w,0.25f64,[targets.Label.Text("stem"),targets.Label.Id(7f64)]);
    let v=interaction.World{..w,objectSlots:Some([]),materialSlots:Some([]),surfaceNormals:Some([]),ownerIds:Some([targets.Label.Id(3f64)])};
    let b=plan(v,0.25f64,[targets.Label.Text("root"),targets.Label.Text("3")]);
    return a.plan.indices==[0,1,2,3,4,5] && b.plan.indices==[2] && b.plan.scale.at_or(2,-1f64)==7f64 &&
        b.plan.next==[-1f64,0f64,5f64,1f64,3f64,4f64] && plan(v,0.25f64,[targets.Label.Id(3f64)]).plan.indices==a.plan.indices;
}
fn test_zero_covariance_and_inactive_rows_cannot_replace_a_group()->Bool {
    let w=cloud([0.1f64,0.11f64,0.12f64,0.13f64]);
    let flat=buffer(w.data).set(20,0.0).set(24,0.0).set(26,0.0).set(49,-31.0);
    let a=plan(interaction.World{..w,data:flat.freeze()},0.25f64,[]);
    return a.plan.indices==[0,1,2,3] && a.plan.next==[-1f64,-1f64,-1f64,-1f64];
}
fn test_numeric_rows_reuse_the_streamed_group_solver()->Bool {
    let q=lod.Input{p:rig.point(0.1f64,0f64,0f64),normal:rig.zero(),alpha:1f64,flags:0f64,
        variance:[0.0002f64,0.0002f64,0.0002f64],style:0f64,fine:0f64,locked:false,labels:[1f64]};
    let a=lod.compile([q,q,lod.Input{..q,labels:[2f64]},lod.Input{..q,locked:true}],0.25f64);
    return a.indices==[0,2,3] && a.representative==[0,0,2,3] && a.next==[1f64,-1f64,-1f64,-1f64];
}
fn test_validate_before_resolving_metadata_or_reserving_rows()->Bool {
    let w=interaction.world(1,[]);
    return interaction.compile(w,0f64,[])==Err("Invalid splat interaction cell") &&
        interaction.compile(w,0.25f64,[])==Err("Invalid splat interaction world") &&
        interaction.compile(w,f64_from_bits(9218868437227405312),[])==Err("Invalid splat interaction cell") &&
        plan(interaction.world(0,[]),0.25f64,[]).cell==0.25f64;
}
