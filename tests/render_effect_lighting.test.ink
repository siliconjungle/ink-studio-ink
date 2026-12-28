module Studio.RenderEffectLightingTests;
import "../src/render_effect_lighting.ink" as light;
import "../src/render_effect_surface.ink" as surface;
import "../src/render_effect_emitter.ink" as fx;
import "../src/render_effect_births.ink" as b;
import "../src/splats_frames.ink" as world;
import "../src/rig.ink" as r;
import "std:json" as j;
import "../src/particle_stage.ink" as ps;
import "../src/render_frame_splats.ink" as frames;
import "render_lit_sphere.ink" as sphereData;
import "render_frame_fixture.ink" as fixture;

fn key(k:String,v:j.Json)->j.Member {return j.Member{key:k,value:v};}
fn label(k:String,name:String)->j.Member {return key(k,j.text(name));}
fn rim()->j.Json {
    let over=j.object([label("type","projected"),label("color","#aabbee")]);
    return j.object([label("name","rim"),key("layers",j.object([key("over",over)]))]);
}
fn sphere()->world.World {
    let w=world.world(sphereData.zeros(1119*16).concat(sphereData.points()).concat(sphereData.zeros(857*16)));
    let rows=repeat_until(1977,buffer(sphereData.zeros(1977*8)),fn(q)=>false,fn(i)=>fn(q)=>q.set(i*8,1.0)).freeze();
    let bindings=rows.take(1119*8).concat(sphereData.normal()).concat(rows.drop(1120*8));
    return world.World{..w,surfaceData:bindings};
}
fn valid(h:fx.Hit)->Bool {
    let n=h.normal.fold(fn(q)=>q,fn(unit)=>r.zero());
    let v=r.unit(r.sub(r.point(0f64,0f64,4f64),h.position));
    let dot=r.dot(n,v);
    return h.index==1119 && h.luma==0.7433333333333333f64 && dot>0f64 && dot<0.5f64;
}
fn original()->Result<fx.Hit,String> {
    let w=sphere();
    let config=light.Scene{..light.scene([light.binding(rim())]),palette:[0,0x222222]};
    let s=light.prepare(w,config,sphereData.options())?;
    let q=fx.Request{scene:w,birth:0f64,serial:3f64,random:b.Dice{seed:13,index:0}};
    let p=light.select(s,q)?;
    if length(s.selector.candidates)!=1977 || p.random.index!=1 {return Err("Unexpected sphere selection");}
    return match p.hit {Some(h)=>Ok(h),None=>Err("Expected a visible surface sample"),};
}
fn test_named_sphere_surface_passes_grazing_and_inherits_the_projected_rim_color()->Bool {
    let hit=original().fold(fn(q)=>q,fn(e)=>fx.hit(r.zero()));
    return hit.rgb==Some(r.point(170f64/255f64,187f64/255f64,238f64/255f64)) && valid(hit);
}
fn test_an_absent_surface_name_selects_no_splats()->Bool {
    let w=world.World{..world.world(sphereData.points()),surfaceData:sphereData.normal()};
    let q=surface.Options{..sphereData.options(),material:surface.Material.Name("absent")};
    let result=light.prepare(w,light.scene([light.binding(rim())]),q);
    return result.fold(fn(s)=>false,fn(msg)=>msg=="Surface emitter selected no splats");
}

// Select the measured sphere row directly, as indices:[1119] on the pin.
// Attach the emitter to the same stage so subsequent alpha changes affect
// both source eligibility and the rows made visible in the particle span.
record Active {surface:light.Prepared,system:fx.System,frame:frames.Frame,}
fn onStage()->Result<Active,String> {
    let e=sphereData.bind()?;
    let s=light.prepare(e.frame.stage.scene,light.scene([light.binding(rim())]),surface.Options{..sphereData.options(),attempts:2})?;
    return Ok(Active{surface:s,system:e.system,frame:e.frame});
}
fn project(a:Active,alpha:f32)->Result<frames.Frame,String> {
    let f=sphereData.visibility(a.frame,alpha);
    return light.emit(a.surface,a.system,f,0.04f64,0.4f64);
}
fn toggle(a:Active)->Result<Bool,String> {
    let shown=project(a,3.0)?;
    let hidden=project(Active{..a,frame:shown},0.0)?;
    let again=project(Active{..a,frame:hidden},3.0)?;
    let span=a.system.span;
    return Ok(shown.effectParticles==[ps.Pool{first:1,n:4}] && fixture.rows(shown,span,2,3798125130) &&
        fixture.rows(hidden,span,0,2166136261) && again.stage.scene.data==shown.stage.scene.data &&
        again.stage.scene.data.at_or(23,0.0)==15645610.0);
}
fn test_lit_births_feed_the_live_pool_and_follow_visibility_across_a_seek()->Bool {
    return onStage().fold(fn(a)=>toggle(a).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);
}
