module Studio.AnimationCurveProxyTests;
import "../src/animation_clock.ink" as clock;
import "../src/animation_curve_draw.ink" as draw;
import "../src/animation_curve_lod.ink" as lod;
import "../src/animation_curve_proxy.ink" as proxy;
import "../src/animation_curve_binding.ink" as cb;
import "../src/animation_playback.ink" as play;
import "../src/animation_skin.ink" as skin;
import "../src/animation_clip.ink" as clip;
import "../src/animation_expression.ink" as expr;
import "../src/animation_motion_layers.ink" as layers;
import "../src/animation_timing.ink" as timing;
import "../src/deform_splats.ink" as d;
import "../src/rig.ink" as r;
fn tracks(x:f64)->List<proxy.Part> {
    return [proxy.Part{points:[r.zero(),r.zero(),r.point(0f64,2f64,0f64)],radius:0.05f64},
        proxy.Part{points:[r.point(0.3f64,0f64,0f64),r.point(0.3f64,2f64,0f64)],radius:0.1f64},
        proxy.Part{points:[r.point(0.8f64,0f64,0f64),r.point(x,2f64,0f64)],radius:0.025f64}];
}
fn test_guide()->Bool {
    let s=proxy.Settings{..proxy.defaults(false),samples:4};
    return proxy.guide(tracks(1.6f64),s).fold(fn(g)=>g.pitch==1.3f64 && g.radius==0.9916666666666668f64,fn(e)=>false);
}

// ee23e527, p02-curve-splats.js aggregatePlan. The first track has
// coincident rest knots, the third sets the largest local pitch.
fn sources()->List<proxy.Source> {
    let colors=[r.identity().x,r.identity().y,r.identity().z];
    let opacity=[0.4f64,0.8f64,1f64];
    var result:Buffer<proxy.Source>=Buffer.empty();
    var i:u32=0;
    for part in tracks(0.8f64) {
        let k=cb.Knots{points:part.points,normals:[],up:r.identity().x};
        let row=cb.segment(length(k.points)-2,part.radius,opacity.at_or(i,0f64));
        let b=cb.Binding{first:1+i,rest:k,closed:false,followNormals:false,rows:[row],hidden:[false]};
        result=result.push(proxy.Source{index:i,binding:b,shades:[r.scale(colors.at_or(i,r.zero()),255f64)]});
        i=i+1;
    }
    return result.freeze();
}
fn plans()->Result<List<proxy.Proxy>,String> {
    let rows=sources();
    let a=proxy.prepare(4,rows,proxy.Settings{..proxy.defaults(false),samples:4})?;
    let b=proxy.prepare(8,rows,proxy.Settings{..proxy.defaults(true),samples:4,transmittance:Some(0.4f64)})?;
    return Ok([a.proxy,b.proxy]);
}
fn test_area_weighted_opacity()->Bool {
    return plans().fold(fn(rows)=>rows.map(fn(a)=>a.opacity)==[0.7142857142857144f64,0.22909090909090907f64] &&
        rows.map(fn(a)=>a.pitch)==[0.5f64,1e-6f64] && rows.map(fn(a)=>a.color.x)==[41f64,41f64],fn(err)=>false);
}
fn rig()->Result<play.Rig,String> {
    var data:Buffer<f32>=buffer_fill(192,0.0);
    for i in 0..11 {
        let q=(i+1)*16;
        if i<3 {data=data.set(q+3,1.0);}
        data=data.set(q+12,0.1).set(q+13,1.0).set(q+15,-1048580.0);
    }
    let world=d.World{data:data.freeze(),frames:[],rows:[]};
    let part=play.part(world,[0],skin.slices(1),1,Some(r.zero()),None)?;
    let s=play.create(world,[part],false)?;
    let proxies=plans()?;
    var stations:Buffer<f32>=buffer_fill(84,0.0);
    for i in 0..11 {
        let q=(i+1)*7;
        let n=if i<3 {0} else {rem_or(i-3,4,0)};
        let count=if i<3 {1.0} else {4.0};
        stations=stations.set(q,1.0).set(q+1,f32_from_f64(f64_from_u32(n))).set(q+2,f32_from_f64(f64_from_u32(n+1))).set(q+3,count);
    }
    let surface=cb.Surface{..s.surface,stations:stations.freeze()};
    let curves=sources().map(fn(a)=>play.Curve{binding:a.binding,autoClosed:false,active:[],
        weights:a.binding.rest.points.map(fn(p)=>cb.joint(0))});
    return Ok(play.Rig{..s,bindings:curves,proxies:proxies,surface:surface});
}
fn program()->layers.Source {
    let code=expr.Program{nodes:[expr.variable(["time"]),expr.constant(2f64),expr.op("mul",[0,1]),expr.constant(0f64)],
        parameters:[],variables:[],values:[2,3,3]};
    return layers.Source{clip:clip.clip("raise",2f64,false,[]),programs:[layers.Track{part:0,channel:"pos",program:code}]};
}
fn animate()->Result<Bool,String> {
    let s=rig()?;
    let a=layers.Layer{..layers.layer("raise",program(),2f64),weight:[timing.key(0f64,[0.5f64])]};
    let stack=layers.create(2f64,[a])?;
    let base=layers.source(clip.clip("rest",2f64,false,[]));
    let frame=play.updateShot(s,base,stack,1f64,0.1f64,[])?;
    let data=frame.draw.display.world.data;
    return Ok(frame.rig.surface.stations.at_or(33,0.0)==1.0 && data.at_or(64,0.0)==1.3666667 &&
        data.at_or(65,0.0)==0.25 && data.at_or(76,0.0)==0.45833334 && data.at_or(141,0.0)==0.25 &&
        data.at_or(16,0.0)==1.0 && frame.draw.display.rows==[1]);
}
fn test_clip_override_to_live_proxy()->Bool {return animate().fold(fn(ok)=>ok,fn(err)=>false);}
fn recovery()->Result<Bool,String> {
    let s=rig()?;
    let positions=tracks(1.6f64).map(fn(a)=>a.points);
    let lost=buffer(positions).set(1,[r.zero(),r.zero()]).freeze();
    let a=proxy.pose(s.surface,s.proxies,lost)?;
    let b=proxy.pose(a.surface,a.proxies,positions)?;
    let data=b.surface.state.world.data;
    return Ok(a.surface.state.world.data.at_or(77,1.0)==0.0 && data.at_or(77,0.0)>0.25 &&
        data.at_or(76,0.0)==0.9916667 && b.proxies.map(fn(p)=>p.pitch)==[1.3f64,1e-6f64]);
}
fn test_collapse_then_recover()->Bool {return recovery().fold(fn(ok)=>ok,fn(err)=>false);}
fn frozen()->Result<Bool,String> {
    let s=rig()?;
    let a=proxy.prepare(4,sources(),proxy.Settings{..proxy.defaults(false),coverage:true,samples:4})?;
    let start=play.Rig{..s,proxies:[a.proxy]};
    let pause=clock.Spec{phase:clock.read(0f64),cues:[clock.cue(0.25f64,Some(0f64),None,false)]};
    let layer=layers.Layer{..layers.layer("halt",program(),2f64),clock:Some(pause)};
    let stack=layers.create(2f64,[layer])?;
    let base=layers.source(clip.clip("rest",2f64,false,[]));
    let frame=play.updateShot(start,base,stack,1f64,0.1f64,[])?;
    let view=r.Transform{axes:r.identity(),offset:r.point(0f64,0f64,-10f64)};
    let camera=lod.Camera{view:view,near:0.01f64,ortho:true,focal:0.1f64,artScale:1f64};
    let live=draw.playback(frame,camera,false,[],[],[],[]);
    let flat=draw.playback(frame,camera,true,[],[],[],[]);
    return Ok(live.data.at_or(16,0.0)==0.5 && live.rows.map(fn(v)=>v.index)==[1,2,3] &&
        flat.rows.map(fn(v)=>v.index)==[4,5,6,7] && flat.stats.replacedSpans==3f64);
}
fn test_custom_clock_to_renderer()->Bool {return frozen().fold(fn(ok)=>ok,fn(e)=>false);}
