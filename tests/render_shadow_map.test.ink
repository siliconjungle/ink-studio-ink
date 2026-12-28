module Studio.RenderShadowMapTests;
import "../src/render_shadow_map.ink" as atlas;
import "../src/render_shadow_volume.ink" as shadow;
import "../src/render_shadow_field.ink" as field;
import "../src/render_volume_lighting.ink" as vol;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

// An upward moon at the origin with extent 2. KIT.rendering.shadowVolume
// (ee23e527) returns axes +X,-Z,+Y. Sample centers are half integers.
fn volume()->shadow.Volume {
    return shadow.Volume{center:r.zero(),basis:shadow.axes(r.point(0f64,1f64,0f64)),extent:2f64};
}
fn grid()->shadow.Grid {return shadow.Grid{width:8,height:8};}
fn filter()->shadow.Filter {
    return shadow.Filter{strength:0.75f64,radius:0f64,bias:0.038f64,sx:0f64,sy:0f64};
}
fn triangle(y:f64)->List<f64> {return [-2f64,y,2f64,2f64,y,2f64,-2f64,y,-2f64];}
fn scene(m:atlas.Mesh,c:Option<atlas.Cloud>)->atlas.Pixels {
    return atlas.raster(volume(),grid(),m,c).fold(fn(p)=>p,fn(e)=>atlas.empty().pixels);
}
fn near(a:f64,b:f64)->Bool {return g.abs(a-b)<0.00000000001f64;}
fn overlapping()->atlas.Mesh {
    let data=triangle(0.5f64).concat(triangle(-1f64)).concat(triangle(1f64));
    return atlas.Mesh{..atlas.triangles(data),ids:[7,7,7,9,9,9,7,7,7]};
}
fn at(y:f64)->r.Point {return r.point(-1.25f64,y,1.25f64);}

// D24 strict LESS, second draw discarding matching ids, then
// shadowVolume.packFragment. Depth .25 rounds to 1024 and .75 to 3071.
// Empty cells repurpose the back depth for a clamped 5 by 5 minimum.
fn test_a_nearer_face_does_not_turn_its_own_back_face_into_a_shadow()->Bool {
    let p=scene(overlapping(),None);
    return p.target.paired && p.packed.at_or(9,0)==0x070fbf40 &&
        p.packed.at_or(36,0)==0x00f040ff && p.packed.at_or(63,0)==0x00ffffff &&
        near(p.depth.at_or(9,0f64),64f64/255f64);
}
fn test_the_clean_receiver_sees_every_foreign_caster_and_ignores_itself()->Bool {
    let p=scene(overlapping(),None);
    let f=filter();
    return atlas.body(p,f,at(0f64),7,false)==1f64 && atlas.body(p,f,at(0f64),9,false)==0.25f64 &&
        atlas.body(p,f,at(0f64),0,false)==0.25f64 && atlas.body(p,f,at(-1.2f64),7,false)==0.25f64;
}
fn test_a_narrow_atlas_matches_the_clamped_pack_cell_at_every_edge()->Bool {
    let tiny=shadow.Grid{width:2,height:4};
    let z:List<f64>=[1f64,0.5f64,1f64,1f64,1f64,0.75f64,0.25f64,1f64];
    let cells=z.map_indexed(fn(i)=>fn(v)=>shadow.packCell(z,1f64,0,tiny,rem_or(i,2,0),quot_or(i,2,0)));
    let target=atlas.Target{volume:volume(),grid:tiny,paired:true};
    var data:Buffer<u32>=Buffer.empty();
    for v in z {data=data.push(g.unsigned(floor(v*16777215f64+0.5f64))).push(16777215);}
    return atlas.finish(target,data.freeze()).packed==cells;
}
fn test_foreign_ties_keep_the_first_id_and_the_second_depth()->Bool {
    let m=atlas.triangles(triangle(1f64).concat(triangle(1f64)));
    let p=scene(atlas.Mesh{..m,ids:[7,7,7,9,9,9]},None);
    return p.packed.at_or(9,0)==0x07004040;
}
fn test_the_first_four_dead_slots_hide_a_caster_and_the_fifth_does_not()->Bool {
    let m=overlapping();
    let a=scene(atlas.Mesh{..m,dead:[0,0,0,7]},None);
    let b=scene(atlas.Mesh{..m,dead:[0,0,0,0,7]},None);
    return a.packed.at_or(9,0)==0x09ffffbf && b.packed.at_or(9,0)==0x070fbf40;
}
fn test_changing_the_winner_moves_the_old_front_ahead_of_a_third_caster()->Bool {
    let data=triangle(-1f64).concat(triangle(0f64)).concat(triangle(1.5f64));
    let m=atlas.Mesh{..atlas.triangles(data),ids:[1,1,1,2,2,2,8,8,8]};
    let p=scene(m,None);
    return p.packed.at_or(9,0)==0x08008020;
}
fn test_a_reversed_indexed_face_covers_the_same_texels_and_skips_an_excluded_run()->Bool {
    let a=overlapping();
    let b=atlas.Mesh{..a,indices:[8,7,6,2,1,0,5,4,3],spans:[0,3,6,3]};
    return scene(b,None)==scene(a,None) && scene(b,None).packed.at_or(9,0)==0x070fbf40;
}
fn test_the_orthographic_depth_plane_clips_per_sample_and_quantizes_to_d24()->Bool {
    let data:List<f64>=[-2f64,3f64,2f64,2f64,-1f64,2f64,-2f64,3f64,-2f64];
    let p=scene(atlas.triangles(data),None);
    return length(p.packed)==0 && p.depth.at_or(0,0f64)==1f64 &&
        near(p.depth.at_or(2,1f64),1048576f64/16777215f64) &&
        near(p.depth.at_or(6,1f64),9437183f64/16777215f64) && p.depth.at_or(7,0f64)==1f64;
}
fn test_the_plane_receiver_rejects_points_outside_its_height_or_bounds()->Bool {
    let p=scene(atlas.triangles(triangle(1f64)),None);
    let plane=shadow.Plane{y:0f64,tolerance:0.1f64,left: -1.5f64,right:0f64,nearZ:0f64,farZ:1.5f64};
    return atlas.surface(p,filter(),at(0.05f64),plane)==0.25f64 &&
        atlas.surface(p,filter(),at(0.11f64),plane)==1f64 &&
        atlas.surface(p,filter(),r.point(-1.55f64,0f64,1f64),plane)==1f64;
}

// Original MoonShadows.prepare, e1d8ce65, emitted a 4-vertex triangle
// strip for instances [1,5) with u_moonScale=.5. Applying casterVertex
// and the unit-disk discard gives rx=1, shear=.5, ry=.5 before scaling.
fn dab(y:f64,alpha:f64,tag:u32)->vol.Caster {
    let c=vol.covariance(r.point(1f64,0f64,-0.5f64),r.point(0.125f64,0f64,0.5f64));
    return vol.Caster{position:r.point(0f64,y,0f64),cov:c,alpha:alpha,tag:tag};
}
fn cloud(scale:f64)->atlas.Cloud {
    let ds=[dab(2f64,2f64,0),dab(1f64,2f64,0),dab(1.5f64,0.99f64,0),dab(1.5f64,2f64,32),
        dab(1.5f64,2f64,64),dab(1.5f64,2f64,0)];
    return atlas.Cloud{dabs:ds,first:1,end:5,scale:scale};
}
fn rows(p:atlas.Pixels)->List<u32> {
    var masks:Buffer<u32>=Buffer.empty();
    for y in 0..8 {
        var mask:u32=0;
        for x in 0..8 {
            let z=p.depth.at_or(8*y+x,1f64);
            if z<1f64 {mask=mask|wrapping_shl(1,x);}
        }
        masks=masks.push(mask);
    }
    return masks.freeze();
}
fn test_original_scale_half_strip_rejects_translucent_and_masked_dabs()->Bool {
    let p=scene(atlas.triangles([]),Some(cloud(0.5f64)));
    return rows(p)==[0,0,0,28,56,0,0,0] && near(p.depth.at_or(27,0f64),0.2500000149011621f64);
}
fn test_a_sheared_opaque_splat_has_a_disk_footprint_instead_of_its_quad()->Bool {
    let p=scene(atlas.triangles([]),Some(cloud(1f64)));
    return rows(p)==[0,0,14,62,124,112,0,0];
}
fn test_clipped_dabs_are_absent_and_the_exact_cutoff_still_casts()->Bool {
    let ds=[dab(2.1f64,2f64,0),dab(-2.1f64,2f64,0),dab(0f64,1f64,0)];
    let c=atlas.Cloud{dabs:ds,first:0,end:3,scale:1f64};
    let p=scene(atlas.triangles([]),Some(c));
    return near(p.depth.at_or(27,0f64),0.5000000298023242f64) && p.depth.at_or(0,0f64)==1f64;
}
fn test_mesh_and_splats_share_an_ordinary_depth_map()->Bool {
    let m=atlas.Mesh{..atlas.triangles(triangle(0f64)),ids:[8,8,8]};
    let p=scene(m,Some(cloud(0.5f64)));
    return !p.target.paired && length(p.packed)==0 &&
        near(p.depth.at_or(9,0f64),0.5000000298023242f64) &&
        near(p.depth.at_or(27,0f64),0.2500000149011621f64);
}

// MoonShadows.prepare: first surface draw emits (0,3),(6,3) twice
// around the excluded character, then one packing triangle. Strength
// .75 -> .4 -> 0 -> .2 leaves the map intact. Dead id 7 forces both
// draws again. Only the commands, uniforms and axes came from the JS
// call; the expected bytes above follow its original shader equations.
fn face(y:f64)->List<f64> {
    return [-2f64,y,2f64,0f64,0f64,2f64,y,2f64,0f64,0f64,-2f64,y,-2f64,0f64,0f64];
}
fn fixture()->field.Surface {
    let data=face(1f64).concat(face(1.8f64)).concat(face(-1f64));
    return field.Surface{..field.surface(1,data,0,[]),characters:[field.Span{first:3,count:3}]};
}
// The original 128² plan controls projection, runs, and cache identity.
// Rasterize those runs on an 8² probe grid within the interpreter budget.
fn renderFrame(prev:atlas.Pass,strength:f64,dead:List<u32>)->Result<atlas.Pass,String> {
    let l=field.Light{..field.light(r.zero(),2f64,r.point(0f64,1f64,0f64)),strength:strength};
    let m=field.Motion{..field.still(),dead:dead};
    let ids:List<u32>=[7,7,7,8,8,8,9,9,9];
    let s=fixture();
    let plan=field.prepare(prev.cache,s,l,m,false)?;
    if !plan.redraw {return atlas.prepare(prev,s,ids,l,m);}
    if plan.spans!=[0,3,6,3] {return Err("Unexpected character in caster range");}
    return atlas.submit(prev,s,ids,m,plan,grid());
}
fn frame(prev:atlas.Pass,strength:f64,dead:List<u32>)->atlas.Pass {
    return renderFrame(prev,strength,dead).fold(fn(p)=>p,fn(e)=>atlas.empty());
}
fn reused(a:atlas.Pass,b:atlas.Pass,c:atlas.Pass,d:atlas.Pass)->Bool {
    return !b.redraw && !c.redraw && !d.redraw && d.pixels==a.pixels &&
        b.filter.strength==0.4f64 && d.filter.strength==0.2f64 &&
        atlas.body(c.pixels,c.filter,at(0f64),0,false)==1f64;
}
fn test_real_surface_cache_retains_both_layers_through_a_strength_change_and_an_off_frame()->Bool {
    let a=frame(atlas.empty(),0.75f64,[]);
    let b=frame(a,0.4f64,[]);
    let c=frame(b,0f64,[]);
    let d=frame(c,0.2f64,[]);
    return a.redraw && a.filter.bias==0.038f64 && a.cache.stamp.fold(fn(k)=>k.size==128,fn(u)=>false) &&
        a.pixels.packed.at_or(9,0)==0x070fbf40 && reused(a,b,c,d);
}
fn test_a_cut_invalidates_the_live_field_key_and_rebuilds_both_layers()->Bool {
    let prior=frame(atlas.empty(),0.2f64,[]);
    let e=frame(prior,0.2f64,[7,0,0,0]);
    return prior.pixels.packed.at_or(9,0)==0x070fbf40 && e.redraw && e.cache!=prior.cache &&
        e.pixels.packed.at_or(9,0)==0x09ffffbf;
}
fn rejected(m:atlas.Mesh,c:Option<atlas.Cloud>)->Bool {
    return atlas.raster(volume(),grid(),m,c).fold(fn(ok)=>false,fn(e)=>true);
}
fn test_a_draw_rejects_invalid_indices_spans_caster_ids_and_pose_ranges()->Bool {
    let m=atlas.triangles(triangle(1f64));
    return rejected(atlas.Mesh{..m,indices:[0,1,3]},None) && rejected(atlas.Mesh{..m,spans:[1,3]},None) &&
        rejected(atlas.Mesh{..m,ids:[7,7,256]},None) && rejected(m,Some(atlas.Cloud{..cloud(1f64),end:1}));
}
