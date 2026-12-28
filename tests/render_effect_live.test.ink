module Studio.RenderEffectLiveTests;

import "../src/render_effect_live.ink" as live;
import "../src/render_effect_lighting.ink" as light;
import "../src/render_effect_surface.ink" as source;
import "../src/render_effect_projection.ink" as projected;
import "../src/render_effect_registry.ink" as reg;
import "../src/rig.ink" as r;
import "render_projection_fixture.ink" as art;
import "render_emitter_fixture.ink" as site;

// tests/projected-effects.test.js:50, including the same assertion inside
// the registered fade callback. The raster must have run first.
fn fade(i:projected.Event)->Result<projected.Pixel,String> {
    if i.name!="fade" || i.sample.base.x+i.sample.base.y<=0.9f64 {return Err("The earlier layer did not reach the shader");}
    return Ok(projected.Pixel{..i.initial,amount:0f64,coverage:if i.time>0.4f64 {0.5f64} else {1f64}});
}
fn fromShader(s:live.Cursor,q:live.Question)->Result<live.Cursor,String> {
    let i=live.event(q,[])?;
    return live.respond(s,q,i,fade(i));
}
fn render(f:live.Capture)->Result<live.Output,String> {
    let t=live.drive(f,live.start(f))?;
    let answer:Result<live.Cursor,String>=match t.pending {
        Some(q)=>fromShader(t.state,q),
        None=>Err("Expected a shader after the raster"),
    };
    let end=answer?;
    return live.finish(f,end);
}
fn scene(c:reg.Registry)->Result<live.Program,String> {
    let b=light.binding(art.layers(art.raster(),art.fade()));
    let options=source.Options{..source.defaults(),lit:true};
    return live.prepare(site.geometry(),light.scene([b]),options,c);
}
fn capture(time:f64)->Result<live.Capture,String> {
    let c=art.registry()?;
    let p=scene(c)?;
    let at=art.incident(0.4f64,time);
    let h=source.Incident{..at,local:r.point(0.4f64,0f64,0.4f64)};
    return live.capture(p,h,c);
}
fn read(time:f64)->Result<live.Output,String> {
    let f=capture(time)?;
    return render(f);
}
fn values(time:f64)->List<f64> {
    let p=read(time).fold(fn(q)=>q,fn(err)=>live.Output{rgb:r.zero(),alpha:0f64,ink:0f64,palette:[]});
    return [p.rgb.x,p.rgb.y,p.rgb.z,p.alpha,p.ink];
}
fn test_the_first_raster_reaches_the_registered_fade_shader_as_opaque_red_ink()->Bool {
    return values(0f64)==[1f64,0f64,0f64,1f64,1f64];
}
fn test_the_next_frame_changes_rgb_and_coverage_without_losing_the_ink()->Bool {
    return values(0.6f64)==[0f64,1f64,34f64/255f64,0.5f64,1f64];
}
fn test_zero_color_amount_preserves_the_earlier_local_palette()->Bool {
    let q=read(0.6f64).fold(fn(row)=>row.palette,fn(e)=>[]);
    return q==[r.point(1f64,0f64,0f64),r.point(0f64,1f64,34f64/255f64)];
}
