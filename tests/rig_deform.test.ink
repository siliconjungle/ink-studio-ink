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
