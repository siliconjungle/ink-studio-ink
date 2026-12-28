module Studio.RenderFrameSplatsTests;
import "../src/render_frame_splats.ink" as fs;
import "../src/rig.ink" as r;
import "../src/splat_builder.ink" as builder;
import "../src/particle_stage.ink" as ps;
import "../src/splats_frames.ink" as world;

fn setup()->Result<fs.Frame,String> {
    let b=builder.makeBuilder(1,[0x0b1114,0x1c3626,0x356b36,0x82b552]);
    let paint=builder.swatch(b.settings,2,3f64);
    let scene=builder.iso(b,r.point(0f64,1f64,0f64),0.1f64,paint);
    let fx=fs.frameSplats(scene,2);
    let other=ps.pool(fx.next,1);
    let w=builder.finish(other.next);
    let s=ps.attach(world.world(w.data),other.pool,w.palette)?;
    return fs.bind(fs.frame(s),fx.pool,false);
}
fn span()->ps.Pool {return ps.Pool{first:1,n:2};}
fn two(d:fs.Draw,t:f64)->fs.Draw {
    let first=fs.point(d,r.point(t,2f64,0f64),fs.defaults());
    return fs.point(first,r.point(5f64,0f64,0f64),fs.defaults());
}
fn one(d:fs.Draw)->fs.Draw {
    let style=fs.Style{..fs.defaults(),width:0.25f64,emissive:false};
    return fs.streak(d,r.point(0f64,1f64,0f64),r.point(2f64,1f64,0f64),style);
}
fn step(f:fs.Frame,t:f64)->Result<fs.Frame,String> {
    return fs.update(f,span(),0f64,t,fn(dt)=>fn(time)=>fn(d)=>if time==0f64 {two(d,time)} else {one(d)});
}
// tests/splat-effects.test.js. The replacement streak resets stroke flags.
// The second previously occupied slot is parked and painter alpha is cleared.
fn reuse(f:fs.Frame)->Result<List<f32>,String> {
    let initial=f.stage.scene.data;
    let a=step(f,0f64)?;
    let b=step(a,1f64)?;
    let q=b.stage.scene.data;
    let writes=ps.transfers(b.stage,0)?;
    let ok=q.take(16)==initial.take(16) && q.drop(48)==initial.drop(48) && b.stage.rows==[1] &&
        a.stage.scene.data.at_or(35,0.0)==2.0 && q.at_or(35,1.0)==0.0 && q.at_or(33,0.0)==-99.0 &&
        b.stage.scene.base.at_or(35,1.0)==0.0 && length(writes)==1;
    if !ok {return Err("Lost the neighboring row, hidden slot or dirty upload");}
    return Ok(q.drop(16).take(12));
}
fn test_a_streak_reuses_two_slots_and_publishes_only_the_dirty_page()->Bool {
    let row=setup().fold(fn(f)=>reuse(f).fold(fn(data)=>data,fn(e)=>[]),fn(e)=>[]);
    return row.take(5)==[1.0,1.0,0.0,2.0,1.0] && row.drop(5)==[0.0,0.0,2504220.0,0.0625,0.0,0.0625,16.0];
}

fn hideAll(f:fs.Frame)->Result<fs.Frame,String> {
    return fs.update(f,span(),0.1f64,2f64,fn(dt)=>fn(t)=>fn(d)=>d);
}
fn protect(f:fs.Frame,mask:List<Bool>)->fs.Frame {
    return fs.Frame{..f,stage:ps.Stage{..ps.clearRows(f.stage),physicsOwned:mask}};
}
fn physics(f:fs.Frame)->Result<Bool,String> {
    let locked=protect(f,[false,true]);
    let both=step(locked,0f64)?;
    let left=step(protect(both,[false,false,true]),1f64)?;
    let cleared=hideAll(protect(left,[false,true,false]))?;
    let first=both.stage.scene.data;
    let second=left.stage.scene.data;
    return Ok(first.at_or(19,1.0)==0.0 && first.at_or(35,0.0)==2.0 &&
        second.at_or(19,0.0)==2.0 && second.at_or(35,0.0)==2.0 &&
        cleared.stage.rows==[0] && cleared.stage.scene.data==second);
}
fn test_physics_ownership_consumes_the_destination_and_protects_both_write_and_hide()->Bool {
    return setup().fold(fn(f)=>physics(f).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);
}
fn invalid(f:fs.Frame)->Bool {
    let overlap=ps.Pool{first:2,n:2};
    let outside=ps.Pool{first:3,n:2};
    return fs.bind(f,span(),false).fold(fn(q)=>false,fn(e)=>true) &&
        fs.bind(f,overlap,false).fold(fn(q)=>false,fn(e)=>true) &&
        fs.bind(f,outside,false).fold(fn(q)=>false,fn(e)=>true) &&
        step(fs.frame(f.stage),0f64).fold(fn(q)=>false,fn(e)=>true);
}
fn test_the_same_span_cannot_be_attached_twice_or_drawn_before_binding()->Bool {
    let empty=fs.frameSplats(builder.makeBuilder(2,[0,0xffffff]),0);
    return builder.finish(empty.next).issue!=None && setup().fold(fn(f)=>invalid(f),fn(e)=>false);
}
fn overflow(d:fs.Draw)->fs.Draw {
    let dry=fs.point(d,r.zero(),fs.Style{..fs.defaults(),density:0f64});
    let first=fs.point(dry,r.zero(),fs.Style{..fs.defaults(),rgb:Some(r.point(0.5f64,0f64,1f64))});
    let full=fs.point(first,r.zero(),fs.Style{..fs.defaults(),depth:true,color:3});
    let more=fs.point(full,r.zero(),fs.defaults());
    if more.accepted || more.used!=2 {return fs.failed(more,"Expected the third visible stroke to overflow");}
    return more;
}
fn colors(f:fs.Frame)->Bool {
    let out=fs.update(f,span(),0f64,0f64,fn(dt)=>fn(t)=>fn(d)=>overflow(d));
    return out.fold(fn(q)=>q.stage.scene.data.at_or(23,0.0)==16711808.0 && q.stage.scene.base.at_or(39,0.0)==5420418.0 &&
        q.stage.scene.data.at_or(43,0.0)==32.0,fn(e)=>false);
}
fn test_zero_density_is_free_and_overflow_refuses_only_the_extra_stroke()->Bool {
    return setup().fold(fn(f)=>colors(f),fn(e)=>false);
}
fn rejects(f:fs.Frame,p:r.Point,s:fs.Style)->Bool {
    let out=fs.update(f,span(),0f64,0f64,fn(dt)=>fn(t)=>fn(d)=>fs.point(d,p,s));
    return out.fold(fn(q)=>false,fn(e)=>true);
}
fn attributes(f:fs.Frame)->Bool {
    let bad=r.point(0f64,f64_from_bits(9218868437227405312),0f64);
    return rejects(f,bad,fs.defaults()) && rejects(f,r.zero(),fs.Style{..fs.defaults(),width:0f64}) &&
        rejects(f,r.zero(),fs.Style{..fs.defaults(),density:-1f64}) &&
        rejects(f,r.zero(),fs.Style{..fs.defaults(),color:4}) &&
        rejects(f,r.zero(),fs.Style{..fs.defaults(),rgb:Some(r.point(0f64,1.01f64,0f64))});
}
fn test_bad_width_density_palette_rgb_and_nonfinite_centers_fail_cleanly()->Bool {
    return setup().fold(fn(f)=>attributes(f),fn(e)=>false);
}
