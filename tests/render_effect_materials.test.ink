module Studio.RenderEffectMaterialsTests;

import "../src/render_effect_lighting.ink" as light;
import "../src/render_effect_surface.ink" as surface;
import "../src/render_effect_emitter.ink" as fx;
import "../src/render_effect_births.ink" as b;
import "../src/portlook_core.ink" as look;
import "../src/rig.ink" as r;
import "render_emitter_fixture.ink" as fixture;
import "std:json" as j;

// KIT.splatEffects.surfaceSource with lit:true, a live two-material
// world, grow.dice(13) and the settings below. Original ee23e527e767bd90a47edc8a817c6774dbfd7a83.
fn key(k:String,v:j.Json)->j.Member {return j.Member{key:k,value:v};}
fn label(k:String,v:String)->j.Member {return key(k,j.text(v));}
fn scalar(k:String,n:String)->j.Member {return key(k,j.number(n));}
fn ink(first:j.Json,second:j.Json)->j.Json {
    return j.object([key("layers",j.object([key("ink",first),key("over",second)]))]);
}
fn finish(layers:j.Json)->light.Scene {
    let entries=j.members(layers).fold(fn(rows)=>rows,fn(e)=>[]);
    let first=light.binding(j.object([label("name","ring")].concat(entries)));
    let second=light.binding(j.object([label("name","stem")]));
    let main=light.Binding{..first,sun:r.point(1f64,0f64,0f64)};
    return light.Scene{..light.scene([main,second]),palette:[0x111111,0x335577]};
}
fn settings(index:u32)->surface.Options {
    return surface.Options{..surface.defaults(),material:surface.Material.Name("ring"),lit:true,indices:Some([index])};
}
fn sample(config:light.Scene,index:u32,t:f64)->Result<fx.Sample,String> {
    let w=fixture.geometry();
    let prepared=light.prepare(w,config,settings(index))?;
    return light.select(prepared,fx.Request{scene:w,birth:t,serial:3f64,random:b.Dice{seed:13,index:0}});
}
fn near(a:f64,x:f64)->Bool {return a>x-1e-12f64 && a<x+1e-12f64;}
fn close(a:r.Point,x:r.Point)->Bool {return near(a.x,x.x) && near(a.y,x.y) && near(a.z,x.z);}
fn matches(config:light.Scene,index:u32,t:f64,want:r.Point)->Bool {
    let result=sample(config,index,t);
    return result.fold(fn(s)=>s.hit.fold(fn(h)=>h.rgb.fold(fn(rgb)=>close(rgb,want),fn(unit)=>false),fn(unit)=>false),fn(e)=>false);
}
fn test_lit_tint_then_projected_multiply_keep_unquantized_surface_color()->Bool {
    let first=j.object([label("type","tint"),label("color","#925614"),scalar("strength","0.25")]);
    let second=j.object([label("type","projected"),key("color",j.array([j.number("1"),j.number("0.2"),j.number("0.3")])),
        label("blend","multiply"),scalar("strength","0.4")]);
    let scene=finish(ink(first,second));
    return matches(scene,3,0f64,r.point(0.3931372549019608f64,0.39733333333333326f64,0.5541176470588235f64));
}
fn test_material_color_is_repainted_before_lit_tint_even_when_authored_last()->Bool {
    let first=j.object([label("type","tint"),scalar("color","1"),scalar("strength","0.25")]);
    let second=j.object([label("type","projected"),label("color","#aa6622"),label("stage","material"),scalar("strength","0.7")]);
    let scene=light.Scene{..finish(ink(first,second)),materialAlbedo:[0,0,0,0x226689]};
    return matches(scene,3,0f64,r.point(0.4846033475468226f64,0.5833333333333335f64,0.7986709620081721f64));
}
fn stop(x:String,tint:String)->j.Json {return j.array([j.number(x),j.text(tint)]);}
fn stops()->j.Json {
    return j.object([key("stops",j.array([stop("0","#220011"),stop("0.5","#ff3300"),stop("1","#aaee44")])),
        key("weights",j.array([j.number("0.2"),j.number("0.5"),j.number("1")]))]);
}
fn ramp(raw:j.Json)->light.Scene {
    let sun=j.object([label("type","diffuse"),key("lightingRamp",raw),scalar("wrap","0.25"),scalar("strength","0.84")]);
    return finish(j.object([key("layers",j.object([key("sun",sun)]))]));
}
fn changing(scene:light.Scene)->light.Scene {
    let first=look.LightKey{time:0f64,direction:[1f64,0f64,0f64]};
    let last=look.LightKey{time:1f64,direction:[0f64,1f64,0f64]};
    return light.Scene{..scene,surfaceLight:[first,last]};
}
fn test_diffuse_wrap_and_visibility_select_weighted_stops_and_the_live_sun_direction()->Bool {
    let base=ramp(stops());
    let animated=changing(base);
    return matches(base,3,0f64,r.point(0.3525614944537862f64,0.5168196261796061f64,0.7626316787738037f64)) &&
        matches(animated,3,0.5f64,r.point(0.6377532777836672f64,0.5114834021090724f64,0.5163450915976007f64)) &&
        matches(animated,0,2f64,r.point(0.848576f64,0.008736000000000002f64,0.011648000000000002f64));
}
fn test_a_transparent_material_consumes_all_attempts_without_invoking_the_emitter()->Bool {
    let opacity=j.object([scalar("facing","0"),scalar("grazing","0")]);
    let result=sample(finish(j.object([key("opacity",opacity)])),3,0f64);
    return result.fold(fn(s)=>s.hit==None && s.random.index==12,fn(e)=>false);
}
fn invalid(q:light.Scene)->Bool {
    return light.prepare(fixture.geometry(),q,settings(3)).fold(fn(s)=>false,fn(e)=>true);
}
fn test_unbound_or_malformed_diffuse_lighting_ramps_are_rejected()->Bool {
    let plain=finish(ink(j.object([label("type","diffuse")]),j.boolean(false)));
    let repeated=j.object([key("stops",j.array([stop("0.2","#110000"),stop("0.2","#224488")]))]);
    return invalid(plain) && invalid(ramp(repeated)) && invalid(ramp(j.object([label("role","missing")])));
}
fn test_unsupported_surface_families_must_supply_a_shader()->Bool {
    let pattern=j.object([label("type","projected"),label("pattern","indexed"),label("color","#ffeedd")]);
    let refraction=j.object([label("type","transmission")]);
    return invalid(finish(ink(pattern,j.boolean(false)))) && invalid(finish(ink(refraction,j.boolean(false))));
}
