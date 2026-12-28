module Studio.RenderRippleFrameTests;

import "../src/render_ripple.ink" as ripple;
import "../src/render_ring_sampler.ink" as rings;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;

// scene-optics.test.js:153. Source order matters for the shared Float32
// storage. The deliberately tilted cross axis is normalized once.
fn tilted()->Result<ripple.Field,String> {
    let o=ripple.Settings{..ripple.defaults(),axis:r.identity().z,cross:r.point(1f64,1f64,0f64),capacity:3,scale:0.42f64};
    let q=ripple.field(o)?;
    let a=ripple.add(q,rings.Drop{at:r.point(1f64,2f64,3f64),start:0.2f64,period:Some(2.5f64),strength:1.2f64})?;
    let b=ripple.add(a,rings.Drop{..rings.drop(r.point(0.2f64,0.5f64,0.3f64)),start:1f64})?;
    return ripple.add(b,rings.Drop{..rings.drop(r.zero()),start:5f64});
}
fn point()->r.Point {return r.point(1.4f64,2.3f64,3.1f64);}
fn close(a:r.Point,b:r.Point)->Bool {return g.len(r.sub(a,b))<1e-11f64;}
fn frame(t:f64,n:u32)->Result<ripple.Frame,String> {
    let s=tilted()?;
    let out:Buffer<f32>=buffer_fill(n,-17.0);
    return ripple.frameInto(s,t,out);
}
fn active(t:f64)->u32 {return frame(t,12).fold(fn(f)=>f.count,fn(e)=>99);}
fn test_the_first_tilted_front_is_excluded_on_the_exact_start()->Bool {
    return active(0.2f64)==0;
}
fn test_one_front_reaches_the_frame_before_the_second_drop_starts()->Bool {
    return active(0.48f64)==1;
}
fn test_late_packets_preserve_insertion_order_until_pruned()->Bool {
    return active(0f64)==0 && active(1.8f64)==2 && active(3.1f64)==2 && active(5.1f64)==3;
}
fn packed(q:ripple.Frame)->Bool {
    return q.count==1 && q.drops==[3.0,2.1213202476501465,0.2800000011920929,1.2000000476837158,-17.0,-17.0];
}
fn test_projected_coordinates_radius_and_strength_use_four_words_and_retain_the_tail()->Bool {
    return frame(0.48f64,6).fold(fn(q)=>packed(q),fn(e)=>false);
}
fn test_storage_is_checked_against_active_fronts_only()->Bool {
    let short=frame(0.48f64,0).fold(fn(q)=>false,fn(e)=>e=="Ripple frame storage is too small");
    let empty=frame(0.2f64,0).fold(fn(q)=>q.count==0,fn(e)=>false);
    return short && empty && frame(0.48f64,4).fold(fn(q)=>q.count==1,fn(e)=>false);
}
fn removeFirst(f:ripple.Field)->Bool {
    let full=ripple.add(f,rings.drop(r.zero())).fold(fn(k)=>false,fn(e)=>true);
    let q=ripple.remove(f,1);
    let early=ripple.frame(q.field,0.48f64).fold(fn(s)=>s.count==0,fn(e)=>false);
    let newId=ripple.add(q.field,rings.drop(r.zero())).fold(fn(s)=>s.serial==4,fn(e)=>false);
    return full && q.removed==1 && early && newId;
}
fn test_removing_a_live_front_releases_capacity_without_recycling_its_handle()->Bool {
    return tilted().fold(fn(s)=>removeFirst(s),fn(e)=>false);
}
fn measured(q:ripple.Frame)->Bool {
    let p=point();
    let x=-0.04759562358020304f64;
    let y=-0.031167676232009025f64;
    return close(ripple.sampleFrame(q,p,0f64),r.point(x,x,-0.013598746959362931f64)) &&
        close(ripple.sampleFrame(q,p,0.23f64),r.point(y,y,-0.008905048626503003f64)) &&
        ripple.sampleFrame(q,p,0.5f64)==r.zero();
}
fn test_the_live_and_packed_normals_match_their_separate_reference_values()->Bool {
    let x=-0.04759533317411232f64;
    let actual=tilted().fold(fn(f)=>ripple.sample(f,point(),0.48f64,0f64),fn(e)=>r.zero());
    return close(actual,r.point(x,x,-0.013598666621174977f64)) && frame(0.48f64,12).fold(fn(q)=>measured(q),fn(e)=>false);
}
fn atTime(f:ripple.Field,t:f64)->Bool {
    let q=ripple.frame(f,t);
    var agree:Bool=true;
    for w in [0f64,0.23f64,0.5f64] {
        let direct=ripple.sample(f,point(),t,w);
        let packedSlope=q.fold(fn(data)=>ripple.sampleFrame(data,point(),w),fn(e)=>r.identity().y);
        agree=agree && g.len(r.sub(direct,packedSlope))<1e-6f64;
    }
    return agree;
}
fn sequence(f:ripple.Field)->Bool {
    var agree:Bool=true;
    for t in [0f64,0.2f64,0.48f64,1.8f64,3.1f64,5.1f64] {
        agree=agree && atTime(f,t);
    }
    return agree;
}
fn test_the_six_source_times_and_three_footprints_follow_the_tilted_plane()->Bool {
    return tilted().fold(fn(f)=>sequence(f),fn(e)=>false);
}
fn reuse()->Result<ripple.Frame,String> {
    let f=tilted()?;
    let full=ripple.frame(f,5.1f64)?;
    return ripple.frameInto(f,0.48f64,buffer(full.drops));
}
fn test_a_short_replay_ignores_retained_words_from_later_frames()->Bool {
    return reuse().fold(fn(q)=>ripple.value(q,7)==1f64 && ripple.value(q,11)==1f64 && measured(q),fn(e)=>false);
}
fn test_equal_positive_and_negative_sources_cancel_without_moving_their_centers()->Bool {
    let d=rings.drop(r.zero());
    let settings=ripple.Settings{..ripple.defaults(),drops:[d,rings.Drop{..d,strength:-1f64}]};
    return ripple.field(settings).fold(fn(q)=>ripple.sample(q,r.identity().x,0.88f64,0f64)==r.zero(),fn(e)=>false);
}
fn test_muted_or_zero_strength_sources_write_no_words()->Bool {
    let drop=rings.drop(r.zero());
    let blank=ripple.Settings{..ripple.defaults(),drops:[rings.Drop{..drop,strength:0f64}]};
    let muted=ripple.Settings{..ripple.defaults(),drops:[drop],amplitude:0f64};
    return silent(blank) && silent(muted);
}
fn silent(s:ripple.Settings)->Bool {
    return ripple.field(s).fold(fn(f)=>ripple.frame(f,1f64).fold(fn(q)=>q.count==0 && q.drops==[0.0,0.0,0.0,0.0],fn(e)=>false),fn(e)=>false);
}

fn destination(q:ripple.Frame)->Bool {
    let p=ripple.sampleFrame(q,point(),0f64);
    let supplied:Buffer<f64>=buffer_fill(4,-31f64);
    let packed=ripple.sampleInto(q,point(),0f64,supplied);
    return packed.fold(fn(a)=>a==[p.x,p.y,p.z,-31f64],fn(e)=>false);
}
fn test_the_provided_slope_output_retains_data_beyond_the_first_three_components()->Bool {
    return frame(0.48f64,12).fold(fn(q)=>destination(q),fn(e)=>false) &&
        frame(0.2f64,12).fold(fn(q)=>destination(q),fn(e)=>false);
}
