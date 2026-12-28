module Studio.RenderEffectEmitterTests;
import "../src/render_effect_emitter.ink" as fx;
import "../src/render_effect_births.ink" as b;
import "../src/render_frame_splats.ink" as fs;
import "../src/splats_effects.ink" as motion;
import "../src/splats_frames.ink" as world;
import "../src/particle_stage.ink" as ps;
import "../src/splat_builder.ink" as builder;
import "../src/rig.ink" as r;
import "render_frame_fixture.ink" as fixture;

// tests/projected-effects.test.js at ee23e527e767bd90a47edc8a817c6774dbfd7a83
// Emission at 0, .39, .85, .39. For every active row W.data[i*16..i*16+12]
// fold the Float32 words in order with (Math.imul(h ^ word,16777619) >>> 0).
record Playback {frame:fs.Frame,system:fx.System,}
fn scene()->builder.Builder {return builder.makeBuilder(2,[0,0xffffff]);}
fn green(p:r.Point)->fx.Hit {
    return fx.Hit{..fx.hit(p),rgb:Some(r.point(0f64,1f64,0f64))};
}
fn source(t:f64,random:b.Dice)->Result<fx.Sample,String> {
    let h=green(r.point(t*0.1f64,0f64,0f64));
    return Ok(fx.Sample{hit:Some(fx.Hit{..h,normal:Some(r.point(0f64,1f64,0f64))}),random:random});
}
fn options()->fx.Options {
    let o=fx.defaults();
    return fx.Options{..o,clock:b.Clock{..o.clock,low:0.3f64,high:0.6f64,rate:30f64,seed:4f64},
        movement:motion.Emitter{..o.movement,drift:r.point(0.1f64,0f64,0f64)}};
}
fn open(o:fx.Options)->Result<Playback,String> {
    let system=fx.emitter(scene(),o);
    let w=builder.finish(system.next);
    let stage=ps.attach(world.world(w.data),system.system.span,w.palette)?;
    let frame=fx.bind(fs.frame(stage),system.system)?;
    return Ok(Playback{frame:frame,system:system.system});
}
fn play(p:Playback,t:f64)->Result<Playback,String> {
    let f=fx.update(p.frame,p.system,0.04f64,t,
        fn(q)=>source(q.birth,q.random),fn(c)=>fx.inherit(c.random))?;
    return Ok(Playback{..p,frame:f});
}
fn rows(p:Playback,n:u32,expected:u32)->Bool {
    return fixture.rows(p.frame,p.system.span,n,expected);
}
record Seek {before:List<f32>,after:List<f32>,}
fn active(data:List<f32>)->List<f32> {
    var out:Buffer<f32>=Buffer.empty();
    var i:u32=0;
    while i<length(data) limit 4096 {
        if data.at_or(i+3,0.0)>0.0 {
            for j in 0..12 {out=out.push(data.at_or(i+j,0.0));}
        }
        i=i+16;
    }
    return out.freeze();
}
fn replay(o:fx.Options)->Result<Seek,String> {
    let raw=open(o)?;
    let start=play(raw,0f64)?;
    let a=play(start,0.39f64)?;
    let later=play(a,0.85f64)?;
    let back=play(later,0.39f64)?;
    let data=a.frame.stage.scene.data;
    let after=back.frame.stage.scene.data;
    let ok=rows(start,0,2166136261) && rows(a,11,70855001) && rows(later,12,948878589) &&
        after.take(11*16)==data.take(11*16) && after.at_or(11*16+3,1.0)==0.0 &&
        after.at_or(11*16+1,0.0)==-99.0 && after.at_or(7,0.0)==65280.0 &&
        back.frame.effectParticles==[ps.Pool{first:0,n:19}];
    if !ok {return Err("Particle words, slot registration or hidden storage changed");}
    return Ok(Seek{before:active(data),after:active(after)});
}
fn test_seek_rebuilds_the_same_visible_rows_and_hides_the_surplus()->Bool {
    let visible=replay(options()).fold(fn(q)=>q,fn(e)=>Seek{before:[],after:[]});
    return length(visible.before)==132 && visible.after==visible.before;
}
fn conditioned(t:f64,k:f64,random:b.Dice)->Result<fx.Sample,String> {
    if k==1f64 {return Ok(fx.Sample{hit:None,random:random});}
    let first=b.draw(random);
    return Ok(fx.Sample{hit:Some(green(r.point(first.value,t,k))),random:first.next});
}
fn color(random:b.Dice)->fx.Choice {
    let q=b.draw(random);
    return fx.constant(if q.value<0.5f64 {1} else {0},q.next);
}
fn selectFrame(p:Playback,t:f64)->Result<Playback,String> {
    let f=fx.update(p.frame,p.system,0.04f64,t,
        fn(q)=>conditioned(q.birth,q.serial,q.random),fn(c)=>color(c.random))?;
    return Ok(Playback{..p,frame:f});
}
fn selective()->Result<Bool,String> {
    let o=fx.defaults();
    let timing=b.Clock{rate:5f64,start:-0.2f64,end:0.6f64,low:1f64,high:1f64,seed:-2f64};
    let gravity=motion.Emitter{..o.movement,gravity:r.point(0.5f64,-9f64,2f64)};
    let campaign=fx.Options{..o,clock:timing,movement:gravity};
    let raw=open(campaign)?;
    let start=selectFrame(raw,0f64)?;
    let q=selectFrame(start,0.59f64)?;
    let data=q.frame.stage.scene.data;
    return Ok(rows(q,3,1205504526) && data.at_or(7,0.0)==16777215.0 &&
        data.at_or(23,1.0)==0.0 && data.at_or(39,0.0)==16777215.0);
}
fn test_source_rejection_and_color_callbacks_advance_independent_serial_streams()->Bool {
    return selective().fold(fn(ok)=>ok,fn(e)=>false);
}

fn rejected(o:fx.Options)->Bool {
    return fx.capacity(o).fold(fn(n)=>false,fn(msg)=>true);
}
fn slotCount(o:fx.Options,n:u32)->Bool {
    return fx.capacity(o).fold(fn(value)=>value==n,fn(msg)=>false);
}
fn test_default_and_extreme_reservations_are_determined_by_the_longest_lifetime()->Bool {
    let o=fx.defaults();
    let atLimit=b.Clock{..o.clock,rate:4095f64,low:1f64,high:1f64};
    let excessive=b.Clock{..atLimit,rate:4096f64};
    let low=b.Clock{..o.clock,rate:0.1f64,low:0.01f64,high:0.02f64};
    let still=motion.Emitter{..o.movement,size:1e-6f64,density:0f64,speed:1000f64,spread:1000f64};
    let failed=fx.emitter(scene(),fx.Options{..o,clock:excessive});
    let w=builder.finish(failed.next);
    return slotCount(o,21) && slotCount(fx.Options{..o,clock:atLimit},4096) &&
        slotCount(fx.Options{clock:low,movement:still},2) && w.issue!=None && w.count==0;
}
fn test_invalid_serial_ranges_do_not_allocate_particle_slots()->Bool {
    let o=fx.defaults();
    let c=o.clock;
    let invalid=[b.Clock{..c,seed:1.1f64},b.Clock{..c,start:1f64,end:1f64},b.Clock{..c,end:1e6f64+1f64},
        b.Clock{..c,low:0f64},b.Clock{..c,low:1f64,high:0.8f64},b.Clock{..c,rate:4096.1f64},b.Clock{..c,rate:0f64}];
    return slotCount(fx.Options{..o,clock:b.Clock{..c,start:-1e6f64}},21) &&
        foldl(invalid,true,fn(q)=>fn(ok)=>ok && rejected(fx.Options{..o,clock:q}));
}
fn test_nonfinite_or_out_of_range_motion_fails_before_reservation()->Bool {
    let o=fx.defaults();
    let m=o.movement;
    let bad=r.point(0f64,0f64,f64_from_bits(9221120237041090560));
    let invalid=[motion.Emitter{..m,gravity:bad},motion.Emitter{..m,drift:bad},motion.Emitter{..m,speed:-0.1f64},
        motion.Emitter{..m,size:0f64},motion.Emitter{..m,size:101f64},motion.Emitter{..m,spread:1001f64},motion.Emitter{..m,density:8.1f64}];
    return foldl(invalid,true,fn(q)=>fn(ok)=>ok && rejected(fx.Options{..o,movement:q}));
}
fn attempt(p:Playback,h:Option<fx.Hit>)->Result<fs.Frame,String> {
    return fx.update(p.frame,p.system,0.04f64,0.4f64,
        fn(q)=>Ok(fx.Sample{hit:h,random:q.random}),fn(c)=>fx.inherit(c.random));
}
fn denied(p:Playback,h:fx.Hit)->Bool {
    return attempt(p,Some(h)).fold(fn(f)=>false,fn(e)=>true);
}
fn badSamples(p:Playback)->Bool {
    let bad=r.point(0f64,1f64,f64_from_bits(9218868437227405312));
    let h=fx.hit(r.zero());
    return attempt(p,None).fold(fn(f)=>f.stage.rows==[0],fn(e)=>false) &&
        denied(p,fx.hit(bad)) && denied(p,fx.Hit{..h,normal:Some(bad)}) &&
        denied(p,fx.Hit{..h,rgb:Some(r.point(1f64,2f64,3f64))});
}
fn test_missed_births_are_quiet_and_bad_surface_attributes_reject_the_frame()->Bool {
    return open(options()).fold(fn(p)=>badSamples(p),fn(e)=>false);
}
fn both()->Result<Bool,String> {
    let first=fx.emitter(scene(),options());
    let second=fx.emitter(first.next,fx.defaults());
    let w=builder.finish(second.next);
    let s=ps.attach(world.world(w.data),first.system.span,w.palette)?;
    let f=fx.bind(fs.frame(s),first.system)?;
    let g=fx.bind(f,second.system)?;
    return paired(g,first.system,second.system);
}
fn paired(g:fs.Frame,first:fx.System,second:fx.System)->Result<Bool,String> {
    let a=play(Playback{frame:g,system:first},0.39f64)?;
    let mixed=play(Playback{frame:a.frame,system:second},0.3f64)?;
    let after=play(Playback{frame:mixed.frame,system:first},0f64)?;
    let split:u32=16*19;
    let active=mixed.frame.stage.scene.data;
    return Ok(mixed.frame.effectParticles==[ps.Pool{first:0,n:19},ps.Pool{first:19,n:21}] &&
        active.at_or(split+3,0.0)>0.0 && active.take(split)==a.frame.stage.scene.data.take(split) &&
        active.drop(split)==after.frame.stage.scene.data.drop(split) && after.frame.stage.scene.data.at_or(3,1.0)==0.0);
}
fn test_distinct_emitter_ranges_seek_independently_in_one_scene()->Bool {
    return both().fold(fn(ok)=>ok,fn(reason)=>false);
}
