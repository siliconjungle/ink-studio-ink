module Studio.RigDeformTests;

import "../src/rig_deform.ink" as d;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as m;
import "../src/animation_deform.ink" as deform;

fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-9f64;}
fn same(a:r.Point,b:r.Point)->Bool {return m.dist(a,b)<1e-9f64;}
fn up()->r.Point {return r.point(0f64,1f64,0f64);}
fn side()->r.Point {return r.point(1f64,0f64,0f64);}
fn front()->r.Point {return r.point(0f64,0f64,1f64);}
fn move(offset:r.Point)->r.Transform {return r.Transform{axes:r.identity(),offset:offset};}

fn test_snow_throw_extension_keeps_the_elbow_and_cuff_attached()->Bool {
    // SlateFormRig.knee and SlateRime.swing in normalized body space.
    let root=r.point(0.265f64,0.689f64,-0.056f64);
    let elbow=r.point(0.37f64,0.45f64,-0.018f64);
    let wrist=r.point(0.386f64,0.258f64,0.015f64);
    let target=r.point(0.238f64,0.764f64,0.453f64);
    let pole=r.point(0.623f64,0.351f64,-0.306f64);
    let mid=d.reachJoint(root,target,pole,m.dist(root,elbow),m.dist(elbow,wrist),0.00014f64);
    let a=d.swingLink(root,elbow,root,mid);
    let b=d.swingLink(elbow,wrist,mid,target);
    let across=m.perp(r.sub(wrist,elbow));
    return same(mid,r.point(0.25396200975568467f64,0.7282566383397273f64,0.23718467852725408f64)) &&
        same(r.place(a,elbow),mid) && same(r.place(b,elbow),mid) && same(r.place(b,wrist),target) &&
        near(m.len(r.apply(b.axes,across)),1f64);
}
fn test_positional_pole_follows_root_translation_and_collinear_fallback()->Bool {
    let root=r.point(2f64,4f64,-5f64);
    let tip=r.add(root,up());
    let pole=r.add(root,r.scale(up(),2f64));
    let mid=d.reachJoint(root,tip,pole,1f64,1f64,0f64);
    return same(mid,r.add(root,r.point(sqrt(0.75f64),0.5f64,0f64)));
}

fn test_lower_rind_retains_the_root_squash_and_local_volume()->Bool {
    // SlatePartDeformation.pumpkin, stretch 0.75. Below y=0.08
    // the lower warp receives 96 percent of the base influence.
    let p=r.point(0.13f64,0.05f64,-0.21f64);
    let base=d.warp(r.zero(),up(),0.75f64,true,r.zero());
    let lower=d.warp(r.zero(),up(),0.78f64,true,r.zero());
    let q=r.place(base,d.stretch(p,lower,0.96f64));
    let width=(0.04f64+0.96f64/sqrt(0.78f64))/sqrt(0.75f64);
    return same(q,r.point(0.13f64*width,0.02958f64,-0.21f64*width));
}

fn test_portrait_wrist_and_finger_inherit_the_banked_arm()->Bool {
    // SlatePortraits.pipistrelle, right middle finger at wave 1.3,
    // bank -0.14, open 1. The source stores basis columns.
    let wave=1.3f64;
    let lag=wave-1.76f64+0.448f64*0.5f64;
    let root=d.rotateAt(r.zero(),r.point(0.115f64+0.036f64*r.sin(wave),0f64,-0.14f64));
    let arm=d.chain(root,d.rotateAt(r.point(0.184f64,0.508f64,0f64),
        r.point(0.126f64*r.sin(wave),0.129f64*r.cos(wave-0.38f64),0.263f64+0.79f64*r.sin(wave))));
    let wrist=d.chain(arm,d.rotateAt(r.point(0.598f64,0.672f64,0.037f64),
        r.point(0.145f64*r.sin(wave-0.92f64),0.151f64+0.044f64*r.cos(wave),-0.256f64+0.584f64*r.sin(wave-0.855f64))));
    let pin=r.point(0.751f64,0.591f64,-0.024f64);
    let finger=d.chain(wrist,d.rotateAt(pin,r.point(0.078f64*r.cos(lag),
        0.23f64*r.sin(lag)+0.073f64*r.cos(lag),0.2365f64*r.sin(lag))));
    return same(r.place(finger,pin),r.place(wrist,pin)) &&
        same(r.place(finger,r.point(0.978f64,0.485f64,0.08f64)),
            r.point(0.7909328533642189f64,1.034380719045794f64,0.19448466413124144f64));
}
fn test_portrait_ear_rotates_about_its_own_bind_pivot()->Bool {
    let wave=1.3f64;
    let ear=d.rotateAt(r.point(0.167f64,0.684f64,0.052f64),r.point(0.139f64*r.sin(wave-1.34f64),
        0.14f64*r.sin(1.48f64*4.44f64),0.11f64*r.cos(wave-1.15f64)));
    return same(r.place(ear,r.point(0.14f64,0.79f64,0.1f64)),
        r.point(0.1305691486069563f64,0.7867080005360336f64,0.10091686511488729f64));
}

fn test_after_uses_the_authored_column_read_for_the_cap()->Bool {
    let joint=r.Transform{axes:r.axes(r.point(0.8f64,-0.6f64,0f64),r.point(0.6f64,0.8f64,0f64),front()),
        offset:r.point(0.12f64,-0.02f64,0.03f64)};
    let cap=d.warp(r.point(0f64,0.695f64,0f64),up(),1.1025f64,true,r.zero());
    let bent=d.after(joint,cap);
    // SlatePartDeformation.after, then createReaperSurface.pose on
    // vertex 9063 at the crown of the indexed showcase mesh.
    let p=r.point(0.0079810731112957f64,1.0986517667770386f64,-0.0017728268867358565f64);
    return same(bent.offset,r.point(0.0772575f64,-0.07699f64,0.03f64)) &&
        same(r.place(bent,p),r.point(-0.5444626919782728f64,0.8973003381604703f64,0.028311593441203944f64)) && same(r.place(d.after(joint,move(r.zero())),p),r.place(joint,p));
}
fn test_after_handles_a_non_symmetric_local_map()->Bool {
    let turn=r.Transform{axes:r.axes(up(),r.scale(side(),-1f64),front()),offset:side()};
    let local=r.Transform{axes:r.axes(front(),side(),up()),offset:up()};
    let q=d.after(turn,local);
    return same(q.axes.x,r.scale(side(),-1f64)) && same(q.axes.y,front()) && same(q.axes.z,up()) && same(q.offset,r.zero());
}
fn test_warp_matches_normalized_axis_map_and_preserves_volume()->Bool {
    let pivot=r.point(1f64,2f64,3f64);
    let axis=r.point(3f64,4f64,0f64);
    let p=r.point(0f64,5f64,1f64);
    let t=d.warp(pivot,axis,1.27f64,true,up());
    let expected=r.add(deform.squash(p,pivot,m.unit(axis),1.27f64,true),up());
    return same(r.place(t,pivot),r.add(pivot,up())) && near(m.det(t.axes),1f64) &&
        same(d.stretch(p,t,1f64),expected) && same(d.stretch(p,t,0f64),p) &&
        same(d.stretch(p,t,0.25f64),m.lerp(p,expected,0.25f64));
}
fn test_squash_nearly_flat_and_fixed_width()->Bool {
    let p=r.point(1f64,2f64,0f64);
    let thin=d.warp(r.zero(),r.zero(),0.01f64,true,r.zero());
    let fixed=d.warp(r.zero(),up(),0.01f64,false,r.zero());
    return same(r.place(thin,p),r.point(1f64/sqrt(0.05f64),0.02f64,0f64)) &&
        same(r.place(fixed,p),r.point(1f64,0.02f64,0f64));
}
// D.squash and D.smear at ee23e527. The player uses a velocity trail,
// while the fieldhand supplies a fixed non-unit direction and length.
fn test_squash_normalizes_arbitrary_and_stationary_axes()->Bool {
    let pivot=r.point(0.2f64,0.7f64,0.1f64);
    let p=r.point(4f64,-1f64,0f64);
    let a=deform.squash(p,pivot,r.point(-2f64,3.75f64,-6f64),0.73f64,true);
    let b=deform.squash(p,pivot,r.zero(),0.73f64,true);
    return same(a,r.point(4.429649015418929f64,-0.881109668520407f64,-0.6707848812982306f64)) &&
        same(b,r.point(4.647563593452961f64,-0.541f64,-0.017041147196130563f64));
}
fn test_player_velocity_smear_remembers_the_front_and_direction_at_rest()->Bool {
    let p=r.point(0.27f64,-0.14f64,0.65f64);
    let tip=r.point(0.5f64,0.28f64,0.31f64);
    let s=deform.smearMap(deform.Smear{..deform.smearDefaults(),extent:0.78f64,power:1.33f64,
        threshold:0.88f64,gain:0.059f64,max:0.279f64});
    let a=deform.smearFrom(s,r.point(2.7f64,4.5f64,-1.35f64),Some(tip));
    let b=deform.smearFrom(a,r.zero(),None);
    let c=deform.smearFrom(b,r.scale(up(),0.88f64),None);
    let e=deform.smearFrom(c,r.point(8f64,10f64,-3f64),None);
    return near(a.len,0.26778433606693547f64) && a.dir==b.dir && b.len==0f64 && deform.smearPoint(b,p)==p &&
        same(deform.smearPoint(a,p),r.point(0.18654539421189592f64,-0.2790910096468402f64,0.691727302894052f64)) &&
        c.len==0f64 && c.dir==up() && e.front==tip && e.len==0.279f64 &&
        same(deform.smearPoint(e,p),r.point(0.1667726185193419f64,-0.2690342268508227f64,0.6887102680552468f64));
}
fn test_fieldhand_drag_has_anchored_tip_and_limited_tail()->Bool {
    let tip=r.point(0.5f64,0.28f64,0.31f64);
    let s=deform.smearMap(deform.Smear{..deform.smearDefaults(),dir:r.point(0f64,0.27f64,0.96f64),
        front:tip,extent:0.118f64,len:0.019f64*0.84f64});
    let a=deform.smearPoint(s,r.point(0.49f64,0.26f64,0.24f64));
    let b=deform.smearPoint(s,r.point(0.4f64,0.2f64,0.1f64));
    return deform.smearPoint(s,tip)==tip && same(a,r.point(0.49f64,0.25800474775146653f64,0.23290576978299204f64)) &&
        same(b,r.point(0.4f64,0.1956789005923842f64,0.08463609099514378f64));
}

// combat/flock.js e1d8ce65. Piece 2 sits directly over the source,
// exercising the deterministic radial fallback.
fn centers()->List<r.Point> {
    return [r.point(-0.8f64,0.2f64,0f64),r.point(0.8f64,0.2f64,0f64),
        r.point(0f64,0.4f64,0f64),r.point(0.24f64,-0.12f64,0.41f64)];
}
fn flock()->deform.BurstMap {
    return deform.burstMap(centers(),Some(r.point(0f64,0.2f64,0f64)),
        deform.Launch{speed:2.38f64,up:0.82f64,gravity:-5.2f64,drag:2.4f64,shrink:0.20f64,life:0.73f64,vary:0.85f64});
}
fn pieceMatches(b:deform.BurstMap,i:u32,t:f64,p:r.Point,scale:f64)->Bool {
    return deform.piece(b,i,t).fold(fn(q)=>same(q.point,p) && near(q.scale,scale),fn(issue)=>false);
}
fn test_flock_sample_and_map_match_the_same_moving_piece_even_after_life()->Bool {
    let b=flock();
    let t=0.327f64;
    let k=0.7601568464560118f64;
    let edge=r.point(0.29f64,-0.03f64,0.35f64);
    return pieceMatches(b,0,t,r.point(-1.2443833541053693f64,0.29751314158276776f64,0f64),k) &&
        pieceMatches(b,1,t,r.point(1.2374760085453627f64,0.3250774770265924f64,0f64),k) &&
        pieceMatches(b,2,t,r.point(0.2764685858757185f64,0.4222344798908031f64,-0.14334867580777155f64),k) &&
        pieceMatches(b,3,t,r.point(0.4125395631960711f64,-0.1393844703200987f64,0.7047550871266215f64),k) &&
        same(deform.burstPoint(b,edge,t),r.point(0.4505474055188717f64,-0.07097035413905767f64,0.6591456763392607f64)) &&
        pieceMatches(b,2,0.946f64,r.point(0.45590735852659137f64,-1.4316579706539987f64,-0.2363874938224787f64),0.2f64);
}
fn test_default_burst_uses_centroid_and_random_access_tracks()->Bool {
    let b=deform.burstMap(centers(),None,deform.burstDefaults());
    let t=0.421f64;
    let k=0.7268362011539596f64;
    return pieceMatches(b,3,t,r.point(0.40389348703835204f64,-0.23889252335538155f64,0.6899847070238514f64),k) &&
        pieceMatches(b,0,t,r.point(-1.2416779645447436f64,0.214472638847236f64,-0.05264185042539093f64),k) &&
        same(deform.burstPoint(b,r.point(0.02f64,0.34f64,-0.06f64),t),
            r.point(-0.13262876671767587f64,0.2843534003951089f64,-0.2950178854180275f64));
}
fn test_burst_frame_tracks_all_independent_pieces_from_one_launch()->Bool {
    let b=flock();
    var ok:Bool=true;
    for t in [-0.1f64,0f64,0.327f64,0.946f64] {
        let f=deform.burstFrame(b,t);
        let points=deform.centersAt(b,f);
        ok=ok && length(points)==4;
        for i in 0..4 {ok=ok && pieceMatches(b,i,t,points.at_or(i,r.zero()),f.scale);}
    }
    return ok && deform.centersAt(b,deform.burstFrame(b,0f64))==centers();
}
fn test_piece_failures_preroll_and_nearest_tie()->Bool {
    let b=deform.burstMap([side(),r.scale(side(),-1f64)],None,
        deform.Launch{..deform.burstDefaults(),drag:0f64,shrink:1f64,vary:0f64,gravity:0f64,up:0f64});
    let nan=f64_from_bits(9221120237041090560);
    return pieceMatches(b,0,-0.3f64,side(),1f64) && deform.burstPoint(b,front(),nan)==front() &&
        deform.piece(b,0,nan).fold(fn(q)=>false,fn(issue)=>true) &&
        deform.piece(b,2,0f64).fold(fn(q)=>false,fn(issue)=>true) &&
        same(deform.burstPoint(b,r.zero(),0.3f64),r.scale(side(),0.48f64));
}
fn test_rigid_joint_keeps_socket_offset_and_follows_stretched_center()->Bool {
    let base=r.pivot(m.rot(up(),r.pi()/2f64),up(),r.point(1f64,3f64,0f64));
    let rigid=d.joint(base,up(),up(),up(),4f64,front(),0f64);
    let full=d.joint(base,up(),up(),up(),4f64,front(),1f64);
    let socket=r.add(up(),side());
    let center=r.point(0.5f64,9f64,1f64);
    return same(r.place(rigid,up()),center) && same(r.place(full,up()),center) &&
        same(r.place(rigid,socket),r.sub(center,front())) &&
        same(r.place(full,socket),m.mad(center,front(),-0.5f64));
}
fn test_fit_planted_segment_and_twist()->Bool {
    let oldStart=front();
    let oldEnd=m.mad(oldStart,side(),2f64);
    let start=r.point(1f64,2f64,3f64);
    let end=m.mad(start,up(),4f64);
    let fit=d.fit(oldStart,oldEnd,start,end);
    let twist=r.Transform{axes:m.rot(side(),0.6f64),offset:oldStart};
    let placed=r.world(twist,fit.axes,fit.offset);
    return same(r.place(placed,r.zero()),start) && same(r.place(placed,r.scale(side(),2f64)),end) &&
        near(m.len(r.apply(placed.axes,up())),1f64/sqrt(2f64)) && near(m.det(placed.axes),1f64);
}
fn test_fit_folded_tip()->Bool {
    let t=d.fit(r.zero(),up(),front(),front());
    return same(r.place(t,up()),front()) && near(m.len(r.apply(t.axes,side())),1f64/sqrt(0.001f64));
}
fn test_fit_reversed_link_keeps_the_planted_tip()->Bool {
    let reverse=d.fit(r.zero(),front(),side(),r.sub(side(),front()));
    let goal=r.point(0.001f64,0f64,-2f64);
    let nearReverse=d.fit(r.zero(),front(),r.zero(),goal);
    return same(r.place(reverse,r.zero()),side()) && same(r.place(reverse,front()),r.sub(side(),front())) &&
        same(r.place(nearReverse,front()),goal) && near(m.det(nearReverse.axes),1f64);
}
fn test_four_unsigned_lanes_and_unscaled_weights()->Bool {
    let palette=[move(side()),move(up()),move(front()),move(r.point(1f64,1f64,1f64))];
    let t=d.skin(palette,d.Binding{j01:65536,j23:196610,w01:131073,w23:262147});
    let high=d.skin(palette,d.Binding{j01:196608,j23:0,w01:4294901760,w23:0});
    return same(r.place(t,up()),r.point(0.5f64,1.6f64,0.7f64)) &&
        same(r.place(high,r.zero()),r.point(1f64,1f64,1f64));
}
fn test_unbound_and_unused_slots()->Bool {
    let palette=[move(front())];
    let empty=d.skin(palette,d.Binding{j01:0,j23:0,w01:0,w23:0});
    let mixed=d.skin(palette,d.Binding{j01:4294901760,j23:0,w01:65535,w23:0});
    return same(r.place(empty,side()),side()) && same(r.place(mixed,side()),r.add(front(),side()));
}
fn test_normal_uses_blended_inverse_transpose()->Bool {
    let a=r.Transform{axes:r.diagonal(3f64,1f64,1f64),offset:r.point(9f64,4f64,-2f64)};
    let b=d.skin([a,move(up())],d.Binding{j01:65536,j23:0,w01:65537,w23:0});
    let n=d.normal(b,r.unit(r.add(side(),up())));
    let tangent=r.apply(b.axes,r.sub(side(),up()));
    return near(r.dot(n,tangent),0f64) && same(n,r.unit(r.point(0.5f64,1f64,0f64)));
}
fn test_mirror_and_collapsed_normal()->Bool {
    let a=r.Transform{axes:r.diagonal(-1f64,1f64,1f64),offset:r.zero()};
    let b=r.Transform{..a,axes:r.diagonal(0f64,1f64,1f64)};
    return same(d.normal(a,side()),r.scale(side(),-1f64)) && same(d.normal(b,side()),side()) &&
        same(d.normal(a,r.zero()),r.zero());
}
fn test_triangle_anchor_follows_painted_face()->Bool {
    let uv:u32=1365+wrapping_shl(1365,12);
    let p=d.anchor(r.zero(),r.scale(side(),3f64),r.scale(up(),6f64),uv,0.002f64);
    let flat=d.anchor(side(),side(),up(),0,0.002f64);
    return same(p.point,r.point(1f64,2f64,0.002f64)) && same(p.normal,front()) && p.area2==18f64 &&
        same(flat.point,side()) && flat.area2==0f64 && same(flat.normal,r.zero());
}
fn test_follow_integrates_moving_target_in_short_steps()->Bool {
    let start=d.pin(r.zero());
    let end=r.scale(side(),0.1f64);
    let a=d.follow(start,end,0.008f64,d.cloth());
    let b=d.follow(start,r.scale(end,0.5f64),0.008f64,d.cloth());
    let c=d.follow(b,end,0.008f64,d.cloth());
    return near(a.velocity.x,0.12f64) && near(a.point.x,0.00096f64) &&
        same(d.lag(c),d.lag(d.follow(start,end,0.016f64,d.cloth()))) &&
        d.follow(a,end,0f64,d.cloth())==a && d.follow(a,up(),0.01f64,d.cloth())==d.pin(up());
}
fn test_follow_limit_preserves_tangent_and_return_velocity()->Bool {
    let tune=d.Spring{..d.cloth(),stiffness:0f64,friction:0f64};
    let outside=d.Follow{point:r.scale(side(),0.2f64),target:r.zero(),velocity:r.point(1f64,2f64,0f64)};
    let a=d.follow(outside,r.zero(),0.008f64,tune);
    let inward=d.Follow{..outside,velocity:r.scale(side(),-1f64)};
    let b=d.follow(inward,r.zero(),0.008f64,tune);
    return near(m.len(d.lag(a)),0.17f64) && near(r.dot(d.lag(a),a.velocity),0f64) &&
        a.velocity.y>1f64 && same(b.velocity,inward.velocity);
}
fn test_impulse_and_relaxation()->Bool {
    let a=d.relax(0f64,0.34f64,33f64,1f64/60f64);
    let b=d.relax(a,0.34f64,33f64,1f64/60f64);
    return d.impulse(-1f64,1f64,2f64)==0f64 && near(d.impulse(0.5f64,1f64,2f64),0.421875f64) &&
        d.impulse(2f64,1f64,2f64)==0f64 && near(b,d.relax(0f64,0.34f64,33f64,1f64/30f64));
}

// Compile the exported maps in a small stage with no host resources.
graphics {
    @vertex @builtin(position)
    fn rigProbe(@builtin(vertex_index) i:u32)->Vec4<f32> {
        let a=d.RigRows(Vec4<f32>(1.0,0.0,0.0,0.5),Vec4<f32>(0.0,2.0,0.0,0.0),Vec4<f32>(0.0,0.0,0.5,0.0));
        let ids=d.rigLanes(i,0u);
        let b=d.rigSkin(a,a,a,a,d.rigWeights(0x00010002u,0u));
        let p=d.rigPoint(b,Vec3<f32>(f32(ids.x),0.0,0.0));
        let up=Vec3<f32>(0.0,1.0,0.0);
        let z=Vec3<f32>(0.0,0.0,0.0);
        let stretched=d.rigStretch(p,z,up,1.12,true,up*0.02,0.7);
        return Vec4<f32>(d.rigSmear(stretched,up,up,0.78,1.33,0.05),1.0);
    }
    @fragment @location(0)
    fn rigPaint(@builtin(position) pixel:Vec4<f32>)->Vec4<f32> {
        let p=pixel.xyz;
        let anchor=d.rigAnchor(p,p+Vec3<f32>(1.0,0.0,0.0),p+Vec3<f32>(0.0,1.0,0.0),0x555555u,0.002);
        let b=d.RigRows(Vec4<f32>(1.0,0.0,0.0,0.5),Vec4<f32>(0.0,1.0,0.0,0.0),Vec4<f32>(0.0,0.0,1.0,0.0));
        return Vec4<f32>(d.rigNormal(b,anchor.normal),min(1.0,anchor.area2*50000.0));
    }
}

fn test_form_rig_sizes_local_columns_before_turning()->Bool {
    let pin=r.point(0.017f64,0.547f64,0.224f64);
    let target=r.point(0.06f64,0.5f64,0.22f64);
    let angles=r.point(0.19f64,-0.43f64,0.23f64);
    let sample=r.add(pin,r.point(0.1f64,0.16f64,0.2f64));
    let head=d.sizedAt(pin,target,angles,r.point(1.41f64,1.38f64,1.22f64));
    let chest=d.squashAt(pin,target,angles,up(),0.84f64);
    return same(r.place(head,pin),target) && same(r.place(chest,pin),target)
        && same(r.place(head,sample),r.point(0.0196916151497315f64,0.6966015004124421f64,0.5164670709308863f64))
        && same(r.place(chest,sample),r.point(0.0271211441660436f64,0.6117201878241523f64,0.4730311245586115f64));
}
fn test_limb_uses_a_directional_pole_and_preserves_pad_rotation()->Bool {
    let hip=r.point(0f64,0.4f64,0f64);
    let elbow=r.point(0f64,0.2f64,0.15f64);
    let goal=r.point(0.1f64,0.1f64,0f64);
    let start=r.add(hip,goal);
    let bend=d.limb(hip,elbow,r.zero(),front(),start,goal,r.rotate_y(r.pi()*0.5f64));
    let a=bend.at_or(0,move(r.zero()));
    let b=bend.at_or(1,move(r.zero()));
    let c=bend.at_or(2,move(r.zero()));
    return same(r.place(a,hip),start) && same(r.place(a,elbow),r.add(elbow,goal))
        && same(r.place(b,elbow),r.place(a,elbow)) && same(r.place(b,r.zero()),goal)
        && same(r.place(c,front()),r.add(goal,side()));
}
fn test_chain_transports_the_guide_and_follows_the_parent()->Bool {
    let path=[r.zero(),up(),r.add(up(),front())];
    let bent=[r.zero(),front(),r.sub(front(),up())];
    let rows=d.bendChain(move(side()),path,bent,side());
    let mid=rows.at_or(1,move(r.zero()));
    let end=rows.at_or(2,move(r.zero()));
    return length(rows)==3 && same(r.place(mid,up()),r.add(side(),front()))
        && same(r.apply(mid.axes,front()),r.scale(up(),-1f64))
        && same(r.place(end,r.add(up(),front())),r.add(side(),r.sub(front(),up())))
        && length(d.bendChain(mid,path,[up()],side()))==0;
}
fn test_abbey_part_order_and_rigid_arm_aim()->Bool {
    let root=move(r.zero());
    let pin=r.point(0f64,0.574f64,0.007f64);
    let head=d.partAt(root,pin,r.point(0.19f64,-0.43f64,0.23f64),r.point(0.1f64,0f64,0f64));
    let sample=r.add(pin,r.point(0.05f64,0.2f64,0.03f64));
    let arm=d.aimAt(head,r.zero(),side(),pin,r.add(pin,r.scale(front(),2f64)));
    return same(r.place(head,sample),r.point(0.07669961102007983f64,0.7711112140909939f64,0.07027923160847281f64))
        && same(r.place(arm,side()),r.place(head,r.add(pin,front())));
}

fn test_profile_twist_does_not_accumulate_into_the_next_ring()->Bool {
    let rest=[r.zero(),up(),r.scale(up(),2f64)];
    let ring=d.Ring{width:0.75f64,twist:r.pi()*0.5f64};
    let base=move(r.zero());
    let chain=d.bendProfile(base,rest,rest,side(),[ring]);
    let first=r.place(chain.at_or(0,base),side());
    let next=r.place(chain.at_or(1,base),side());
    return same(first,r.scale(front(),-0.75f64)) && same(next,side());
}
fn test_reach_fixes_root_and_saturates_a_distant_target()->Bool {
    let rest=[r.zero(),up(),r.scale(up(),3f64)];
    let path=d.reach(rest,[1f64,2f64],r.scale(up(),12f64),1f64,7);
    return same(path.at_or(0,up()),r.zero()) && same(path.at_or(1,r.zero()),up()) &&
        same(path.at_or(2,r.zero()),r.scale(up(),3f64));
}

// SlateRime.aperture measures the jaw tip in skull coordinates, even
// after the skull has pitched and turned into the speaking pose.
fn test_hinged_child_preserves_parent_pin_and_speech_gap()->Bool {
    let pin=r.point(0f64,0.757f64,0.214f64);
    let tip=r.point(0f64,0.758f64,0.284f64);
    let skull=d.rotateAt(r.point(0f64,0.764f64,0.17f64),r.point(-0.11f64,0.23f64,0f64));
    let rest=0.027f64+0.022f64*r.sin(1.69f64*0.123f64);
    let shut=d.hingeX(skull,pin,rest);
    let open=d.hingeX(skull,pin,rest+0.279f64);
    let gap=m.dist(r.place(open,tip),r.place(shut,tip));
    return same(r.place(open,pin),r.place(skull,pin)) && gap>0.019f64 && gap<0.02f64;
}

fn test_palette_preserves_row_order_and_translation()->Bool {
    let id=r.Transform{axes:r.identity(),offset:r.zero()};
    let t=r.Transform{axes:r.diagonal(2f64,3f64,4f64),offset:r.point(1f64,2f64,-1f64)};
    let words=d.paletteWords([id,t]);
    return length(words)==24 && words.at_or(10,0)==0x3f800000 &&
        words.drop(12)==[0x40000000,0,0,0x3f800000,0,0x40400000,0,0x40000000,0,0,0x40800000,0xbf800000];
}
