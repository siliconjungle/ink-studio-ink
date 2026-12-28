module Studio.RenderEffectFinishTests;

import "std:json" as j;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;
import "../src/render_effect_lighting.ink" as light;
import "../src/render_effect_finish.ink" as shine;
import "../src/surface_look.ink" as look;

// Direct ee23e527 SurfaceLook.prepare + SurfaceLook.shade fixture.
// Material orientation is Z, origin [0.1,0.2,-0.15], scale .8, seed 13.
// The sample is at [-.3,.25,.65] with upward normal. Lobe anisotropy,
// rotation, visibility and normal variation are all active.
fn item(k:String,value:j.Json)->j.Member {return j.Member{key:k,value:value};}
fn number(k:String,n:String)->j.Member {return item(k,j.number(n));}
fn label(k:String,n:String)->j.Member {return item(k,j.text(n));}
fn options(name:String)->j.Json {
    if name=="noise" {return j.object([label("type","noise"),number("amplitude","0.21"),number("scale","0.6")]);}
    if name=="waves" {return j.object([label("type","waves"),number("amplitude","0.16"),number("speed","1.15")]);}
    return j.boolean(false);
}
fn settings(name:String)->j.Json {
    let origin=j.array([j.number("0.1"),j.number("0.2"),j.number("-0.15")]);
    return j.object([label("direction","z"),number("seed","13"),number("scale","0.8"),item("origin",origin),item("normal",options(name))]);
}
fn gloss(kind:String)->List<j.Member> {
    let pair=j.array([j.number("0.27"),j.number("0.51")]);
    let base=[label("type",kind),label("color","#cc8844"),item("roughness",pair),number("rotation","0.45"),number("strength","0.83")];
    if kind=="fiber" {return base.concat([label("axis","x"),number("figure","0.12"),number("scale","0.52"),number("shift","0.17")]);}
    if kind=="sheen" {return base.concat([number("directional","0.65"),number("power","1.7")]);}
    return base;
}
fn frame()->light.Geometry {
    let y=r.identity().y;
    let v=light.unit(r.point(-0.28f64,1f64,0.36f64),y);
    let l=light.unit(r.point(0.4f64,1f64,-0.55f64),y);
    return light.Geometry{normal:y,view:v,sun:l,visibility:0.74f64};
}
fn surface(name:String,size:f64)->Result<shine.Face,String> {
    let s=shine.shape(settings(name))?;
    return Ok(shine.orient(s,frame(),r.point(-0.3f64,0.25f64,0.65f64),0.26f64,size));
}
fn shade(kind:String,name:String)->Result<r.Point,String> {
    let f=surface(name,0f64)?;
    let layer=shine.prepare(gloss(kind),look.Palette{colors:[],roles:[]},0f64)?;
    return Ok(shine.apply(layer,f,r.point(0.1f64,0.2f64,0.3f64),0.83f64));
}
fn close(kind:String,name:String,expected:r.Point)->Bool {
    return shade(kind,name).fold(fn(q)=>g.len(r.sub(q,expected))<1e-10f64,fn(e)=>false);
}
fn test_rotated_specular_on_flat_matches_the_original_radiance()->Bool {
    return close("specular","flat",r.point(0.5090711163663356f64,0.39479576969825503f64,0.2805204230301745f64));
}
fn test_rotated_specular_on_waves_matches_the_original_radiance()->Bool {
    return close("specular","waves",r.point(0.39107388208819827f64,0.33860661051818963f64,0.28613933894818105f64));
}
fn test_rotated_specular_on_noise_matches_the_original_radiance()->Bool {
    return close("specular","noise",r.point(0.4891556377096815f64,0.38531220843318165f64,0.28146877915668184f64));
}
fn test_rotated_fiber_on_flat_matches_the_original_radiance()->Bool {
    return close("fiber","flat",r.point(0.3645443337759985f64,0.325973492274285f64,0.2874026507725715f64));
}
fn test_rotated_fiber_on_waves_matches_the_original_radiance()->Bool {
    return close("fiber","waves",r.point(0.2894009011361041f64,0.2901909053029067f64,0.29098090946970934f64));
}
fn test_rotated_fiber_on_noise_matches_the_original_radiance()->Bool {
    return close("fiber","noise",r.point(0.3146672587393838f64,0.30222250416161134f64,0.28977774958383884f64));
}
fn test_rotated_sheen_on_flat_matches_the_original_radiance()->Bool {
    return close("sheen","flat",r.point(0.10456538544321373f64,0.20217399306819703f64,0.2997826006931803f64));
}
fn test_rotated_sheen_on_waves_matches_the_original_radiance()->Bool {
    return close("sheen","waves",r.point(0.10069194097113783f64,0.20032949570054184f64,0.2999670504299458f64));
}
fn test_rotated_sheen_on_noise_matches_the_original_radiance()->Bool {
    return close("sheen","noise",r.point(0.10761559480614759f64,0.20362647371721315f64,0.2996373526282787f64));
}
fn test_large_footprint_suppresses_both_sources_of_normal_variation()->Bool {
    return surface("waves",1f64)==surface("flat",0f64) && surface("noise",1f64)==surface("flat",0f64) &&
        surface("flat",0f64).fold(fn(f)=>f.axis.normal==r.identity().y,fn(e)=>false);
}
fn test_a_one_entry_roughness_pair_does_not_become_isotropic()->Bool {
    let m=[label("type","specular"),item("roughness",j.array([j.number("0.2")]))];
    return shine.prepare(m,look.Palette{colors:[],roles:[]},0f64).fold(fn(p)=>false,fn(e)=>true);
}
