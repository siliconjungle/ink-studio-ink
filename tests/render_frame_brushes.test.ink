module Studio.RenderFrameBrushesTests;
import "../src/render_frame_brushes.ink" as brush;
import "../src/render_frame_splats.ink" as frame;
import "../src/animation_frames.ink" as shape;
import "../src/particle_stage.ink" as pool;
import "../src/splat_builder.ink" as builder;
import "../src/rig.ink" as r;
import "render_frame_fixture.ink" as fixture;

fn setup(capacity:u32)->Result<frame.Frame,String> {
    let s=pool.create(builder.makeBuilder(2,[0,0xffffff]),capacity)?;
    return frame.bind(frame.frame(s),s.pool,false);
}
fn centered(d:frame.Draw,t:f64)->frame.Draw {
    let s=brush.Spiral{..brush.spiral(),axis:r.point(2f64,0f64,0f64),inner:1f64,outer:2f64,
        height:4f64,turns:0f64,phase:t*r.pi()/2f64,arms:2,segments:2};
    return brush.vortex(d,r.point(1f64,2f64,3f64),s);
}
fn phases(f:frame.Frame)->Result<List<f32>,String> {
    let a=frame.update(f,f.stage.pool,0f64,0f64,fn(dt)=>fn(t)=>fn(d)=>centered(d,t))?;
    let b=frame.update(a,a.stage.pool,0.02f64,1f64,fn(dt)=>fn(t)=>fn(d)=>centered(d,t))?;
    let first=a.stage.scene.data;
    let next=b.stage.scene.data;
    // Hash the original Float32Array directly. The last covariance's YZ
    // component is -0, which would be converted to 0 by JSON serialization.
    if next.at_or(1,0.0)!=3.25 || !fixture.rows(b,b.stage.pool,4,1920007587) {
        return Err("Vortex frame changed after rotation");
    }
    return Ok(first);
}
fn test_vortex_phase_rotates_the_streaks_about_an_arbitrary_axis_and_preserves_height()->Bool {
    let first=setup(4).fold(fn(f)=>phases(f).fold(fn(q)=>q,fn(e)=>[]),fn(e)=>[]);
    let heights=[first.at_or(0,0.0),first.at_or(16,0.0),first.at_or(32,0.0),first.at_or(48,0.0)];
    return heights==[2.0,4.0,2.0,4.0] && first.at_or(2,0.0)==1.75 && first.at_or(34,0.0)==4.25;
}
// KIT.frameSplats at ee23e527e767bd90a47edc8a817c6774dbfd7a83,
// draw.sweep(sections,{width:.04,spacing:.2,color:1,density:2}).
fn strip()->List<shape.Section> {
    return [shape.Section{base:r.zero(),tip:r.point(0f64,0.4f64,0f64)},
        shape.Section{base:r.point(0.3f64,0.1f64,0f64),tip:r.point(0.2f64,0.5f64,0.1f64)}];
}
fn sweep(d:frame.Draw)->frame.Draw {
    let paint=brush.Ribbon{..brush.ribbon(),width:0.04f64,spacing:0.2f64,color:1,density:2f64};
    return brush.sweep(d,strip(),paint);
}
fn closed(f:frame.Frame)->Result<Bool,String> {
    let g=frame.update(f,f.stage.pool,0f64,0f64,fn(dt)=>fn(t)=>fn(d)=>sweep(d))?;
    let data=g.stage.scene.data;
    return Ok(data.take(4)==[0.06407614797353745,0.08904555439949036,0.04319483041763306,2.0] &&
        data.drop(320).take(4)==[0.21666666865348816,0.4333333373069763,0.0833333358168602,2.0] &&
        fixture.rows(g,g.stage.pool,21,3288817738));
}
fn test_sweep_writes_the_four_faces_and_both_end_caps_with_full_covariance()->Bool {
    return setup(21).fold(fn(f)=>closed(f).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);
}
fn fallback(d:frame.Draw)->frame.Draw {
    let q=sweep(d);
    if q.accepted || q.used!=0 {return frame.failed(q,"A sweep must fit as a unit");}
    let v=brush.vortex(q,r.zero(),brush.Spiral{..brush.spiral(),arms:4294967295,segments:2});
    if v.accepted || v.used!=0 {return frame.failed(v,"A vortex must fit as a unit");}
    return frame.point(v,r.zero(),frame.defaults());
}
fn partial(f:frame.Frame)->Bool {
    let g=frame.update(f,f.stage.pool,0f64,0f64,fn(dt)=>fn(t)=>fn(d)=>fallback(d));
    return g.fold(fn(q)=>q.stage.scene.data.at_or(3,0.0)==2.0 && q.stage.scene.data.at_or(19,1.0)==0.0,fn(e)=>false);
}
fn test_insufficient_capacity_leaves_the_draw_open_for_a_fallback_point()->Bool {
    return setup(20).fold(fn(f)=>partial(f),fn(e)=>false);
}
