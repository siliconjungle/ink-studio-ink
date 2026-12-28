module Studio.RenderEffectSurfaceTests;

import "../src/render_effect_surface.ink" as surface;
import "../src/render_effect_emitter.ink" as fx;
import "../src/render_effect_births.ink" as b;
import "../src/rig.ink" as r;
import "render_emitter_fixture.ink" as fixture;

fn prepare(q:surface.Options)->Result<surface.Source,String> {
    return surface.surfaceSource(fixture.geometry(),["ring","stem"],q);
}
fn query()->fx.Request {return fx.Request{scene:fixture.geometry(),birth:2f64,serial:12f64,random:b.Dice{seed:13,index:0}};}
fn ring()->surface.Options {
    return surface.Options{..surface.defaults(),material:surface.Material.Name("ring")};
}
fn mixed()->surface.Options {
    return surface.Options{..surface.defaults(),indices:Some([1,2,2,3]),eye:Some(r.point(0f64,4f64,4f64)),grazing:0.99f64};
}
fn next(s:fx.Sample,n:u32,value:f64)->Bool {
    return s.random.index==n && b.draw(s.random).value==value;
}
fn red(h:fx.Hit)->Bool {
    let p=r.point(0.5403023058681398f64,0f64,-0.8414709848078965f64);
    return h.position==p && h.normal==Some(p) && h.index==0 && h.time==2f64 && h.luma==0.3f64;
}
fn rotating()->Result<Bool,String> {
    let named=prepare(ring())?;
    let a=surface.raw(named,query())?;
    let slot=prepare(surface.Options{..surface.defaults(),material:surface.Material.Slot(1),indices:Some([1,0])})?;
    let q=query();
    let moving=surface.camera(slot,Some(r.point(4f64,q.birth,-4f64)));
    let z=surface.raw(moving,q)?;
    return Ok(named.candidates==[0,1,3] && next(a,3,0.04816685197874904f64) && next(z,1,0.36011716164648533f64) &&
        a.hit==z.hit && z.hit.fold(fn(h)=>red(h),fn(unit)=>false));
}
fn test_spinning_surface_preserves_the_birth_position_normal_and_dice_after_hidden_rows()->Bool {
    return rotating().fold(fn(ok)=>ok,fn(e)=>false);
}
fn daylight(h:fx.Hit)->Bool {
    return h.index==3 && h.position==r.point(-0.20000000298023224f64,0.20000000298023224f64,-0.5f64) &&
        h.rgb==Some(r.point(1f64/3f64,2f64/3f64,1f64)) && h.luma==0.6166666666666667f64;
}
fn rejectBack()->Result<Bool,String> {
    let ids=prepare(mixed())?;
    let a=surface.raw(ids,query())?;
    let stem=prepare(surface.Options{..surface.defaults(),material:surface.Material.Name("stem"),eye:mixed().eye})?;
    let z=surface.raw(stem,query())?;
    return Ok(ids.candidates==[1,2,2,3] && a.hit.fold(fn(h)=>daylight(h),fn(unit)=>false) &&
        next(a,10,0.6555668637156487f64) && z.hit==None && next(z,12,0.2912685133051127f64));
}
fn test_ordered_duplicate_indices_backfaces_and_invisible_samples_spend_one_draw_each()->Bool {
    return rejectBack().fold(fn(ok)=>ok,fn(e)=>false);
}
fn bias(s:surface.Source,p:f64)->Result<fx.Sample,String> {
    return surface.select(s,query(),fn(incident)=>surface.unlit(incident),fn(h)=>Some(p));
}
fn chances()->Result<Bool,String> {
    let ids=prepare(mixed())?;
    let a=bias(ids,0.2f64)?;
    let dim=prepare(surface.Options{..ring(),minLuma:0.96f64,attempts:2})?;
    let z=bias(dim,0f64)?;
    return Ok(a.hit==None && next(a,14,0.5607174669858068f64) && z.hit==None &&
        next(z,2,0.0705908453091979f64) && bias(ids,f64_from_bits(9221120237041090560)).fold(fn(h)=>false,fn(e)=>true));
}
fn test_weighted_trials_spend_extra_dice_only_when_visible_and_bright_enough()->Bool {
    return chances().fold(fn(ok)=>ok,fn(e)=>false);
}
fn selected()->Result<Bool,String> {
    let source=prepare(surface.Options{..ring(),minLuma:0.31f64,attempts:16})?;
    let a=surface.select(source,query(),fn(incident)=>surface.unlit(incident),fn(h)=>Some(if h.index==3 {0.5f64} else {0f64}))?;
    return Ok(a.hit.fold(fn(h)=>daylight(h),fn(unit)=>false) && next(a,13,0.16639575641602278f64));
}
fn test_a_weighted_visible_hit_retains_the_exact_remaining_stream()->Bool {
    return selected().fold(fn(ok)=>ok,fn(e)=>false);
}

fn invalid(q:surface.Options)->Bool {
    return prepare(q).fold(fn(ok)=>false,fn(reason)=>true);
}
fn test_bad_indices_materials_camera_thresholds_and_attempt_counts_fail_before_sampling()->Bool {
    let base=surface.defaults();
    let bad=r.point(1f64,0f64,f64_from_bits(9218868437227405312));
    let rejected=[surface.Options{..base,material:surface.Material.Slot(0)},
        surface.Options{..base,indices:Some([4])},surface.Options{..base,indices:Some([0,5])},
        surface.Options{..base,minLuma:-0.01f64},surface.Options{..base,grazing:1.00001f64},
        surface.Options{..base,eye:Some(bad)},surface.Options{..base,attempts:0},surface.Options{..base,attempts:129}];
    return foldl(rejected,true,fn(s)=>fn(ok)=>ok && invalid(s));
}
fn custom(s:surface.Source)->Result<fx.Sample,String> {
    return surface.select(s,query(),fn(h)=>customColor(h),fn(hit)=>None);
}
fn customColor(h:surface.Incident)->Result<surface.Shade,String> {
    if h.normal!=r.point(1f64,0f64,0f64) || h.local!=h.normal || h.sample.normal==h.normal || h.visibility!=0.5f64 {
        return Err("Custom lighting expects the unspun shading coordinates");
    }
    return Ok(surface.Shade{rgb:r.point(0.2f64,0.3f64,0.4f64),alpha:0.6f64});
}
fn shadeSpin()->Result<Bool,String> {
    let s=prepare(surface.Options{..ring(),lit:true,indices:Some([0])})?;
    let a=custom(s)?;
    let p=r.point(0.5403023058681398f64,0f64,-0.8414709848078965f64);
    return Ok(a.hit.fold(fn(h)=>h.position==p && h.normal==Some(p) &&
        h.rgb==Some(r.point(0.2f64,0.3f64,0.4f64)),fn(unit)=>false) &&
        surface.raw(s,query()).fold(fn(item)=>false,fn(reason)=>true));
}
fn test_supplied_shading_keeps_rest_normal_and_rotated_launch_axis_separate()->Bool {
    return shadeSpin().fold(fn(ok)=>ok,fn(e)=>false);
}
