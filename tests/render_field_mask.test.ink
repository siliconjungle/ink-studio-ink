module Studio.RenderFieldMaskTests;

import "render_effect_fixture.ink" as fixture;
import "../src/render_field_mask.ink" as mask;
import "../src/render_effect_field.ink" as field;
import "../src/render_effect_context.ink" as bank;
import "../src/splats_effects.ink" as fx;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;

// ee23e527 splat-effects.js prepareMask with a counted frame adapter
// over KIT.splatEffects.field. At times 0,0,1,1,0, then after stamp,
// the original called frame at [0,1,0,0].
fn ash()->mask.Definition {
    return mask.Definition{..mask.definition("ash","warm"),mode:2,invert:true};
}
fn at(time:f64)->mask.Location {return mask.location(r.point(0.25f64,0.5f64,0f64),time);}
fn reader()->Result<mask.Reader,String> {
    let live=fixture.populated()?;
    let c=bank.context([bank.paint("ash",live)],None)?;
    return mask.prepare(ash(),c,false);
}
fn close(a:f64,b:f64)->Bool {return g.abs(a-b)<1e-7f64;}
fn validOnly(c:bank.Context)->Result<Bool,String> {
    let s=mask.prepare(ash(),c,true)?;
    let hit=mask.sample(s,at(0f64))?;
    return Ok(hit.coverage==1f64 && !hit.sampled && hit.next.previous==None);
}
fn absent(c:bank.Context)->Bool {
    return mask.prepare(ash(),c,false).fold(fn(s)=>false,fn(e)=>true) &&
        validOnly(c).fold(fn(ok)=>ok,fn(e)=>false);
}
fn test_validation_alone_permits_a_missing_source_but_still_normalizes_zero()->Bool {
    return bank.context([],None).fold(fn(c)=>absent(c),fn(e)=>false);
}
fn invalid()->Result<Bool,String> {
    let live=fixture.populated()?;
    let c=bank.context([bank.paint("ash",live)],None)?;
    let unknown=mask.Definition{..ash(),channel:"lost"};
    let invalidRange=mask.Definition{..ash(),lo:1f64};
    return Ok(mask.prepare(unknown,c,true).fold(fn(s)=>false,fn(e)=>true) &&
        mask.prepare(invalidRange,c,true).fold(fn(s)=>false,fn(e)=>true));
}
fn test_validation_never_accepts_a_missing_channel_on_an_existing_field()->Bool {
    return invalid().fold(fn(ok)=>ok,fn(e)=>false);
}
fn unavailable()->Result<Bool,String> {
    let s=reader()?;
    let a=mask.mapped(s,at(0f64),None)?;
    let b=mask.sample(s,mask.Location{..at(0f64),position:None})?;
    return Ok(a.next.previous==None && b.next.previous==None && !a.sampled && !b.sampled &&
        a.coverage==0f64 && b.coverage==0f64);
}
fn test_missing_coordinates_do_not_touch_the_frame_even_with_invert()->Bool {
    return unavailable().fold(fn(ok)=>ok,fn(e)=>false);
}
fn twice(s:mask.Reader,t:f64,expected:f64)->Result<mask.Reader,String> {
    let a=mask.sample(s,at(t))?;
    let b=mask.sample(a.next,at(t))?;
    if !a.sampled || a.reused || !b.reused || !close(a.coverage,expected) || a.coverage!=b.coverage {
        return Err("Frame did not change exactly once");
    }
    return Ok(b.next);
}
fn seek()->Result<mask.Reader,String> {
    let s=reader()?;
    let zero=twice(s,0f64,0.9507520012557507f64)?;
    let later=twice(zero,1f64,1f64)?;
    return twice(later,0f64,0.9507520012557507f64);
}
fn test_out_of_order_seek_reuses_only_the_present_time()->Bool {
    return seek().fold(fn(s)=>s.previous.fold(fn(frame)=>frame.time==0f64 && frame.revision==2,
        fn(unit)=>false),fn(e)=>false);
}
fn update(s:mask.Reader)->Result<mask.Reader,String> {
    let base=fixture.populated()?;
    let b=field.brush([field.value("warm",0.7f64)]);
    let next=field.stamp(base,field.event(0.25f64,0f64,0f64,b))?;
    return mask.replace(s,bank.paint("ash",next));
}
fn changed()->Result<Bool,String> {
    let prior=seek()?;
    let updated=update(prior)?;
    let fresh=twice(updated,0f64,0.25075197219848633f64)?;
    let old=mask.sample(prior,at(0f64))?;
    return Ok(old.reused && close(old.coverage,0.9507520012557507f64) &&
        fresh.previous.fold(fn(frame)=>frame.revision==3,fn(unit)=>false));
}
fn test_same_time_stamp_invalidates_only_the_replaced_reader()->Bool {
    return changed().fold(fn(ok)=>ok,fn(e)=>false);
}
fn spaces()->Result<Bool,String> {
    let initial=reader()?;
    let spec=mask.Definition{..ash(),world:true,invert:false};
    let s=update(mask.Reader{..initial,settings:spec})?;
    let a=mask.sample(s,mask.Location{..at(0f64),world:Some(r.point(-0.75f64,0.25f64,-1f64))})?;
    let b=mask.sample(a.next,at(0f64))?;
    return Ok(close(a.coverage,0.75f64) && close(b.coverage,0.7492480278015137f64) && b.reused);
}
fn test_world_space_falls_back_to_position_only_if_the_world_point_is_absent()->Bool {
    return spaces().fold(fn(ok)=>ok,fn(e)=>false);
}
fn external(q:mask.Request)->Option<f64> {
    if q.channel=="warm" && q.point.y==0.5f64 && q.time==2f64 {return Some(q.coords.u+q.coords.v);}
    return None;
}
fn host(time:f64)->Result<f64,String> {
    let uv=fx.UV{u:0.125f64,v:0.25f64};
    return mask.external(ash(),["warm"],at(time),Some(uv),fn(q)=>external(q));
}
fn test_typed_custom_field_receives_both_coordinate_systems_and_missing_channel_values_are_zero()->Bool {
    return host(2f64).fold(fn(v)=>v==0.625f64,fn(e)=>false) &&
        host(1f64).fold(fn(v)=>v==1f64,fn(e)=>false);
}
