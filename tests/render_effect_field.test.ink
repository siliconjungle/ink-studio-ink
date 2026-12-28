module Studio.RenderEffectFieldTests;
import "../src/render_effect_field.ink" as fx;
import "../src/geometry_domain.ink" as domain;
import "../src/geometry_math.ink" as g;
import "../src/rig.ink" as r;
import "render_effect_fixture.ink" as scene;

// ee23e527. Run kit/pam-splat-effects.js on kit/p82-stable-fluids.js
// gridDomain, with the real K.mix and SplatEffects helpers. The rows
// below come from frame(t).data(name) in that channel order, including
// the per-write Float32 rounding in the original renderer.
fn live()->Result<fx.Field,String> {
    let s=scene.start()?;
    let a=fx.stamp(s,scene.lamp())?;
    let b=fx.stampMany(a,[scene.bell(),scene.ring(),scene.sigil()])?;
    return fx.stroke(b,scene.track());
}
fn at(time:f64)->Result<fx.Render,String> {
    let field=live()?;
    return fx.frame(field,time);
}
fn near(a:f64,b:f64)->Bool {return g.abs(a-b)<0.00000001f64;}
fn matches(f:fx.Frame,n:String,values:List<f64>)->Bool {
    return fx.data(f,n).fold(fn(v)=>v==values,fn(unit)=>false);
}
fn warmNow()->List<f64> {
    return [0.5199537873268127f64,0.12313313782215118f64,-0.12274056673049927f64,0.20691107213497162f64,
        0.2894364297389984f64,0f64,0f64,0.029870422556996346f64,
        0.4171777367591858f64,0.695020318031311f64,0.7751704454421997f64,0.6830121874809265f64];
}
fn frostNow()->List<f64> {
    return [0.8187307715415955f64,0.6114946603775024f64,0.6114946603775024f64,0.3806852698326111f64,
        0.40936538577079773f64,0f64,0f64,0.05305375158786774f64,
        0.1287318468093872f64,0.3806852698326111f64,0.40936538577079773f64,0.3806852698326111f64];
}
fn markNow()->List<f64> {
    return [0f64,0.15000000596046448f64,0.30000001192092896f64,0.30000001192092896f64,
        0f64,0f64,0.30000001192092896f64,0.30000001192092896f64,
        0.75f64,0.75f64,1f64,1f64];
}
fn warmBefore()->List<f64> {
    return [0.6618726849555969f64,0.5148594975471497f64,0.22313757240772247f64,0.047842174768447876f64,
        0.22313757240772247f64,0f64,0f64,0.30905747413635254f64,
        0.5015339255332947f64,0.5789240002632141f64,0.2858940362930298f64,0.047842174768447876f64];
}
fn frostBefore()->List<f64> {
    return [0.951229453086853f64,0.6711874604225159f64,0.19481179118156433f64,0.06785305589437485f64,
        0.19481179118156433f64,0f64,0f64,0.43832650780677795f64,
        0f64,0.06785305589437485f64,0.19481179118156433f64,0.06785305589437485f64];
}
fn markBefore()->List<f64> {
    return [0f64,0f64,0f64,0f64,
        0f64,0f64,0f64,0f64,
        0.75f64,0.75f64,0.27850341796875f64,0f64];
}
fn warmAfter()->List<f64> {
    return [0.5098468065261841f64,0.41382738947868347f64,0.17256872355937958f64,0.16385102272033691f64,
        0.17256872355937958f64,0f64,0f64,0f64,
        0.42402365803718567f64,0.5382097363471985f64,0.550858736038208f64,0.5288578867912292f64];
}
fn frostAfter()->List<f64> {
    return [0.740818202495575f64,0.5227213501930237f64,0.26136067509651184f64,0.3381178379058838f64,
        0.26136067509651184f64,0f64,0f64,0f64,
        0.3210332691669464f64,0.3381178379058838f64,0.26136067509651184f64,0.3381178379058838f64];
}
fn markAfter()->List<f64> {
    return [0f64,0.15000000596046448f64,0.30000001192092896f64,0.30000001192092896f64,
        0f64,0f64,0.30000001192092896f64,0.30000001192092896f64,
        0.75f64,0.75f64,1f64,1f64];
}
fn original(f:fx.Frame)->Bool {
    return matches(f,"warm",warmNow()) && matches(f,"frost",frostNow()) && matches(f,"mark",markNow());
}
fn test_the_original_disk_ring_stamp_and_stroke_share_three_float32_planes()->Bool {
    return at(1f64).fold(fn(v)=>v.image.revision==3 && length(v.image.active)==8 && original(v.image),fn(e)=>false);
}
fn before(f:fx.Frame)->Bool {
    return matches(f,"warm",warmBefore()) && matches(f,"frost",frostBefore()) && matches(f,"mark",markBefore());
}
fn rewind()->Result<Bool,String> {
    let a=at(1f64)?;
    let b=fx.frame(a.next,0.25f64)?;
    let c=fx.frame(b.next,1f64)?;
    return Ok(!b.reused && !c.reused && before(b.image) && c.image==a.image);
}
fn test_seeking_backward_rebuilds_only_the_events_alive_at_the_requested_time()->Bool {
    return rewind().fold(fn(ok)=>ok,fn(e)=>false);
}
fn after(f:fx.Frame)->Bool {
    return length(f.active)==7 && matches(f,"warm",warmAfter()) &&
        matches(f,"frost",frostAfter()) && matches(f,"mark",markAfter());
}
fn test_a_moving_negative_source_leaves_at_the_exact_end_of_its_lifetime()->Bool {
    return at(1.5f64).fold(fn(v)=>after(v.image),fn(e)=>false);
}
fn masked(f:fx.Frame)->Bool {
    return fx.sample(f,"warm",-0.4f64,0.05f64)==0f64 && fx.sample(f,"frost",-0.5f64,0f64)==0f64 &&
        near(fx.sample(f,"warm",0.01f64,0.03f64),0.04135657097408161f64) &&
        near(fx.sample(f,"frost",0.01f64,0.03f64),0.02220802377173289f64) &&
        near(fx.sample(f,"mark",0.01f64,0.03f64),0.3325598914912361f64);
}
fn test_sampling_excludes_closed_cells_and_renormalizes_the_remaining_neighbors()->Bool {
    return at(1f64).fold(fn(v)=>masked(v.image),fn(e)=>false);
}
fn edges(f:fx.Frame)->Bool {
    return fx.sample(f,"mark",1f64,1.5f64)==1f64 && fx.sample(f,"mark",1.001f64,0.75f64)==0f64 &&
        near(fx.sample(f,"frost",-1f64,-1.5f64),0.8187307715415955f64) &&
        fx.sample(f,"gone",0f64,0f64)==0f64 && fx.data(f,"gone")==None;
}
fn test_the_outer_corners_are_closed_bounds_and_unknown_channels_are_absent()->Bool {
    return at(1f64).fold(fn(v)=>edges(v.image),fn(e)=>false);
}
fn trace(f:fx.Frame,n:String,x:u32,y:u32,score:f64,count:u32,id:Option<String>)->Bool {
    return fx.traceCell(f,n,x,y).fold(fn(t)=>near(t.value,score) && t.contributors==count && t.source==id,fn(e)=>false);
}
fn traces(f:fx.Frame)->Bool {
    return trace(f,"warm",2,0,-0.12274056673049927f64,3,Some("bell")) &&
        trace(f,"warm",2,2,0.7751704454421997f64,4,Some("chalk")) &&
        trace(f,"frost",2,2,0.40936538577079773f64,1,Some("ring")) &&
        trace(f,"mark",2,2,1f64,4,Some("sigil")) && trace(f,"warm",1,1,0f64,0,None);
}
fn test_trace_reports_the_strongest_absolute_source_and_all_contributors()->Bool {
    return at(1f64).fold(fn(v)=>traces(v.image),fn(e)=>false);
}
fn rejectedTrace(f:fx.Frame,n:String,x:u32,y:u32)->Bool {
    return fx.traceCell(f,n,x,y).fold(fn(t)=>false,fn(e)=>true);
}
fn test_a_trace_requires_an_existing_channel_and_an_interior_cell()->Bool {
    return at(1f64).fold(fn(v)=>rejectedTrace(v.image,"other",0,0) &&
        rejectedTrace(v.image,"mark",4,0) && rejectedTrace(v.image,"warm",0,3),fn(e)=>false);
}
fn cache()->Result<Bool,String> {
    let a=at(1f64)?;
    let b=fx.stampMany(a.next,[])?;
    let c=fx.frame(b,1f64)?;
    return Ok(c.reused && c.image==a.image && b.revision==3);
}
fn test_an_empty_batch_keeps_the_cached_snapshot_and_revision()->Bool {
    return cache().fold(fn(ok)=>ok,fn(e)=>false);
}
fn invalidation()->Result<Bool,String> {
    let a=at(1f64)?;
    let b=fx.stamp(a.next,scene.lamp())?;
    let c=fx.frame(b,1f64)?;
    return Ok(!c.reused && c.image.revision==4 && original(a.image) && !original(c.image));
}
fn test_a_new_write_invalidates_the_same_time_without_mutating_the_old_frame()->Bool {
    return invalidation().fold(fn(ok)=>ok,fn(e)=>false);
}
fn erased()->Result<Bool,String> {
    let a=at(1f64)?;
    let b=fx.frame(fx.clear(a.next),1f64)?;
    return Ok(!b.reused && b.image.revision==4 && length(b.image.active)==0 &&
        length(b.image.cells)==36 && foldl(b.image.cells,true,fn(v)=>fn(ok)=>ok && v==0f64));
}
fn test_clear_preserves_the_domain_but_removes_work_sources_and_samples()->Bool {
    return erased().fold(fn(ok)=>ok,fn(e)=>false);
}
fn rejects(s:Result<fx.Field,String>)->Bool {return s.fold(fn(v)=>false,fn(e)=>true);}
fn validation(f:fx.Field)->Bool {
    let bad=fx.brush([fx.value("gone",1f64)]);
    let m=fx.Brush{..scene.sigil().brush,speed:0.1f64};
    let r0=fx.event(0f64,0f64,0f64,bad);
    return rejects(fx.stampMany(f,[scene.lamp(),r0])) && rejects(fx.stamp(f,fx.event(0f64,0f64,0f64,m))) &&
        rejects(fx.stroke(f,fx.Stroke{..scene.track(),keys:[r.zero(),r.zero()]})) && f.revision==0;
}
fn test_an_invalid_batch_stroke_or_spreading_mask_cannot_commit_a_partial_write()->Bool {
    return scene.start().fold(fn(f)=>validation(f),fn(e)=>false);
}
fn test_channels_spacing_open_cells_and_grid_size_have_the_original_limits()->Bool {
    let a=fx.channel("ice");
    return rejects(fx.field(scene.layout(),[],[a,a])) && rejects(fx.field(scene.layout(),[],[fx.channel("bad name")])) &&
        rejects(fx.field(scene.layout(),[true],[a])) && rejects(fx.field(fx.grid(769,1),[],[a])) &&
        rejects(fx.field(domain.Grid{..scene.layout(),dx:0f64},[],[a]));
}
fn test_stroke_budget_reserves_one_stamp_for_the_last_key()->Bool {
    let a=fx.Stroke{..scene.track(),spacing:1f64,keys:[r.zero(),r.point(4096f64,0f64,0f64)]};
    return scene.start().fold(fn(f)=>rejects(fx.stroke(f,a)),fn(e)=>false);
}
fn heavy()->Result<fx.Field,String> {
    let names=["a","b","c","d","e","f","g","h"];
    let f=fx.field(fx.grid(128,128),[],names.map(fn(n)=>fx.channel(n)))?;
    let b=fx.Brush{..fx.brush(names.map(fn(n)=>fx.value(n,1f64))),radius:100f64};
    let events:Buffer<fx.Event>=buffer_fill(123,fx.event(0f64,0f64,0f64,b));
    return fx.stampMany(f,events.freeze());
}
fn test_frame_work_is_rejected_before_splatting_over_sixteen_million_samples()->Bool {
    return heavy().fold(fn(f)=>fx.frame(f,0f64).fold(fn(v)=>false,fn(e)=>true),fn(e)=>false);
}
