module Studio.RenderLitSphere;
import "../src/render_effect_surface.ink" as surface;
import "../src/render_effect_emitter.ink" as fx;
import "../src/render_effect_births.ink" as b;
import "../src/splats_frames.ink" as world;
import "../src/rig.ink" as r;
import "../src/particle_stage.ink" as ps;
import "../src/render_frame_splats.ink" as frames;
import "../src/splats_effects.ink" as motion;
import "../src/splat_builder.ink" as builder;

// ee23e527e767bd90a47edc8a817c6774dbfd7a83 tests/projected-effects.test.js.
// makeBuilder(2,[0,0x222222]), sculpt a radius .55 ball at res .05 with
// a named "rim" finish. All 1977 slots bind to material 1. Only row
// 1119 selected by grow.dice(13) is sampled here. Keep its actual data
// and normals and park all other positions to avoid copying a whole bake.
fn zeros(n:u32)->List<f32> {
    let z:f32=0.0;
    return buffer_fill(n,z).freeze();
}
fn points()->List<f32> {return [
    -0.47759491205215454,-0.07288821786642075,0.2628505527973175,3.0,
    0.000301340245641768,-0.00003202753214281984,0.0001278821291634813,2236962.0,
    0.000524494331330061,0.000017990660126088187,0.00045716544263996184,0.0,0.0,0.0,0.0,0.0
];}
fn normal()->List<f32> {return [1.0,-0.8653789758682251,-0.12174288183450699,0.4861048460006714,0.620948076248169,0.0,0.0,0.0];}
fn options()->surface.Options {
    return surface.Options{..surface.defaults(),material:surface.Material.Name("rim"),eye:Some(r.point(0f64,0f64,4f64)),
        grazing:0.5f64,lit:true,minLuma:0.45f64,attempts:100};
}

record Bound {system:fx.System,frame:frames.Frame,}
fn emitter()->fx.Options {
    let o=fx.defaults();
    let timing=b.Clock{..o.clock,low:0.75f64,high:0.75f64,rate:4f64,seed:13f64};
    let style=motion.Emitter{..o.movement,speed:0.2f64,spread:0.1f64,size:0.01f64};
    return fx.Options{clock:timing,movement:style};
}
fn bind()->Result<Bound,String> {
    let b0=builder.makeBuilder(2,[0,0x222222]);
    let paint=builder.swatch(b0.settings,1,3f64);
    let start=builder.iso(b0,world.triple(points(),0),0.01f64,paint);
    let e=fx.emitter(start,emitter());
    let built=builder.finish(e.next);
    let w=world.World{..world.world(built.data),surfaceData:normal().concat(zeros(4*8))};
    let stage=ps.attach(w,e.system.span,built.palette)?;
    let f=fx.bind(frames.frame(stage),e.system)?;
    return Ok(Bound{system:e.system,frame:f});
}
fn visibility(f:frames.Frame,alpha:f32)->frames.Frame {
    let s=f.stage;
    let w=world.World{..s.scene,data:buffer(s.scene.data).set(3,alpha).freeze()};
    return frames.Frame{..f,stage:ps.Stage{..s,scene:w}};
}
