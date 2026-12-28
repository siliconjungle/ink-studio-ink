module Studio.RenderRippleTests;

import "../src/render_ripple.ink" as ripple;
import "../src/render_ring_sampler.ink" as rings;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;

// scene-optics.test.js:27. Keep the same add, remove and prune sequence.
fn started()->Result<ripple.Field,String> {
    let f=ripple.field(ripple.Settings{..ripple.defaults(),scale:0.45f64,width:Some(0.6f64)})?;
    return ripple.add(f,rings.Drop{..rings.drop(r.zero()),start:0.5f64});
}
fn x(t:f64,footprint:f64)->r.Point {
    return started().fold(fn(f)=>ripple.sample(f,r.identity().x,t,footprint),fn(e)=>r.identity().y);
}
fn test_future_and_outside_the_moving_front_are_still()->Bool {
    return x(0.3f64,0f64)==r.zero() && x(0.7f64,0f64)==r.zero();
}
fn test_the_authored_impact_reaches_the_probe_and_fades_at_large_footprints()->Bool {
    let hit=x(1.4f64,0f64);
    return g.abs(hit.x-0.21886905819001942f64)<1e-12f64 && hit.y==0f64 && hit.z==0f64 && x(1.4f64,2f64)==r.zero();
}
fn test_a_removed_handle_is_not_reusable_or_a_second_source()->Bool {
    return started().fold(fn(f)=>removed(f),fn(e)=>false);
}
fn removed(f:ripple.Field)->Bool {
    let after=ripple.remove(f,f.serial);
    let twice=ripple.remove(after.field,f.serial);
    return after.removed==1 && twice.removed==0 && ripple.sample(after.field,r.identity().x,1.4f64,0f64)==r.zero();
}
fn pruned()->Result<ripple.Removed,String> {
    let a=started()?;
    let b=ripple.remove(a,a.serial).field;
    let c=ripple.add(b,rings.Drop{..rings.drop(r.zero()),period:Some(3f64)})?;
    let d=ripple.add(c,rings.drop(r.zero()))?;
    return ripple.prune(d,5f64,2f64);
}
fn test_prune_removes_one_expired_packet_and_keeps_the_repeater()->Bool {
    let removedCount=pruned().fold(fn(s)=>s.removed,fn(e)=>0);
    return removedCount==1;
}
fn live(f:ripple.Field)->Bool {
    let a=rings.ringSampler(f.normal,r.identity().x,0.9f64,0f64);
    let b=ripple.sample(f,r.identity().x,3.9f64,0f64);
    let cleared=ripple.clear(f);
    let empty=rings.ringSampler(cleared.normal,r.identity().x,0.9f64,0f64);
    return g.len(r.sub(a,b))<1e-12f64 && a.x>0.1f64 && empty==r.zero() && f.serial==3 && cleared.serial==3;
}
fn test_the_live_normal_reads_repeat_and_clear_after_removal()->Bool {
    return pruned().fold(fn(s)=>live(s.field),fn(e)=>false);
}
fn ok(q:ripple.Settings)->Bool {return ripple.field(q).fold(fn(s)=>true,fn(e)=>false);}
fn test_nonperpendicular_or_zero_axes_do_not_define_a_field()->Bool {
    let defaults=ripple.defaults();
    let bad=ripple.Settings{..defaults,cross:r.point(0.000011f64,0f64,1f64)};
    let valid=ripple.Settings{..defaults,cross:r.point(0.00001f64,0f64,1f64)};
    return !ok(bad) && ok(valid) && !ok(ripple.Settings{..defaults,axis:r.zero()});
}
fn test_rejects_bad_capacity_and_excess_initial_drops()->Bool {
    let s=ripple.defaults();
    let both=[rings.drop(r.zero()),rings.drop(r.zero())];
    return !ok(ripple.Settings{..s,capacity:0}) && !ok(ripple.Settings{..s,capacity:65}) &&
        !ok(ripple.Settings{..s,capacity:1,drops:both});
}
fn test_zero_or_negative_repeat_is_distinct_from_absent_repeat()->Bool {
    let d=rings.drop(r.zero());
    return !rings.valid(rings.Drop{..d,period:Some(0f64)}) && !rings.valid(rings.Drop{..d,period:Some(-2f64)}) && rings.valid(d);
}
fn test_zero_speed_and_negative_damping_are_invalid_even_if_no_drops_are_active()->Bool {
    let s=ripple.defaults();
    return !ok(ripple.Settings{..s,speed:0f64}) && !ok(ripple.Settings{..s,damping:-0.001f64}) &&
        !ok(ripple.Settings{..s,width:Some(0f64)}) && !ok(ripple.Settings{..s,amplitude:-0.1f64});
}
fn pruneAt(t:f64)->u32 {
    let f=started();
    return f.fold(fn(s)=>ripple.prune(s,t,2f64).fold(fn(out)=>out.removed,fn(e)=>9),fn(e)=>9);
}
fn test_pruning_keeps_the_rear_edge_exactly_on_the_supplied_reach()->Bool {
    return pruneAt(3.1f64)==0 && pruneAt(3.100001f64)==1;
}
