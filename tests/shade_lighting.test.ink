module Studio.ShadeLightingTests;

import "../src/shade_pbr.ink" as pbr;
import "../src/shade_lighting.ink" as light;
import "../src/rig.ink" as r;
import "shade_pbr_fixture.ink" as f;

fn white()->r.Point {return r.point(1f64,1f64,1f64);}
fn front()->r.Point {return r.point(0f64,0f64,1f64);}
fn sample()->light.Sample {return light.sample(white(),r.zero(),front(),front());}
fn shade(plan:pbr.Plan,q:light.Sample)->light.Output {
    return light.shade(plan,plan.defaultId,q,fn(i,p,n)=>1f64);
}
fn test_footprint_quantizes_before_adding_quarter_pixel_offsets()->Bool {
    let cells=light.footprint<List<f64>>(-0.25f64,4.5f64,2f64,fn(x,y)=>[x,y]);
    let edge=light.footprint<f64>(4f64,-2f64,2f64,fn(x,y)=>x+10f64*y);
    return cells==[[-1.5f64,4.5f64],[-0.5f64,4.5f64],[-1.5f64,5.5f64],[-0.5f64,5.5f64]] &&
        edge==[-10.5f64,-9.5f64,-0.5f64,0.5f64];
}
fn test_original_cobalt_swatch_and_sideways_light()->Bool {
    let plan=f.plan(pbr.prepare(f.cobalt(),None,pbr.options()));
    let sideways=f.plan(pbr.prepare(f.cobalt(),Some(f.json("[{\"direction\":[1,0,0]}]")),pbr.options()));
    let lit=light.shade(plan,plan.defaultId,sample(),fn(i,p,n)=>1f64);
    let dark=shade(sideways,sample());
    return f.hex(lit.color)==0x60d7ce && lit.directSpecular.x>0.1f64 && dark.color==r.zero() && dark.directSpecular==r.zero();
}
fn test_unbound_surface_preserves_color_and_direct_specular()->Bool {
    let plan=f.plan(pbr.prepare(f.cobalt(),None,pbr.options()));
    let q=light.Sample{..sample(),color:r.point(-2f64,0.5f64,2f64),directSpecular:white()};
    let pass=light.Output{color:q.color,directSpecular:white()};
    let bound=shade(plan,q);
    return light.shade(plan,0,q,fn(i,p,n)=>0f64)==pass && light.shade(plan,2,q,fn(i,p,n)=>0f64)==pass &&
        bound==shade(plan,sample()) && bound.directSpecular!=white();
}
fn tap()->light.Tap {
    return light.Tap{position:r.zero(),normal:front(),view:front(),coverage:1f64,shadowNormal:r.zero()};
}
fn covered(plan:pbr.Plan,taps:List<Option<light.Tap>>)->light.Output {
    return shade(plan,light.Sample{..sample(),highlightSamples:Some(taps)});
}
fn between(value:f64,lo:f64,hi:f64)->Bool {return value>lo && value<hi;}
fn test_original_four_taps_preserve_misses_and_partial_pixel_coverage()->Bool {
    let p=f.load("{\"materials\":{\"cobalt\":{\"baseColor\":\"#263247\",\"roughness\":0.35,\"highlight\":{\"color\":\"#60d7ce\",\"threshold\":0.1},\"lightingRamp\":{\"stops\":[[0,\"#000000\"],[1,\"#000000\"]]}}},\"default\":\"cobalt\",\"environment\":{\"intensity\":0},\"lights\":[{\"direction\":[0,0,1],\"intensity\":2}],\"specularSampling\":true}");
    let t:Option<light.Tap>=Some(tap());
    let taps=light.Sample{..sample(),highlightSamples:Some([t,t,t,t])};
    let full=light.shade(p,p.defaultId,taps,fn(i,point,n)=>1f64);
    let partial=covered(p,[t,None,None,None]);
    let missed=covered(p,[None,None,None,None]);
    let a=partial.color;
    return full.color==shade(p,sample()).color && f.hex(full.color)==0x60d7ce && missed.color==r.zero() &&
        between(a.x,0f64,full.color.x) && between(a.y,0f64,full.color.y) && between(a.z,0f64,full.color.z) &&
        missed.directSpecular==r.zero() && f.near(partial.directSpecular,r.scale(full.directSpecular,0.25f64)) &&
        covered(p,[])==missed && covered(p,[Some(light.Tap{..tap(),coverage:-1f64})])==missed;
}
fn swatch(plan:pbr.Plan,x:f64,visibility:f64)->u32 {
    let q=light.Sample{..sample(),position:r.point(4f64,0f64,0f64),restPosition:Some(r.point(x,0f64,0f64))};
    let lit=light.shade(plan,plan.defaultId,q,fn(index,point,n)=>visibility);
    return f.hex(lit.color);
}
fn test_original_band_thresholds_and_full_occlusion()->Bool {
    let plan=f.plan(pbr.prepare(f.band(),None,pbr.options()));
    let receiver=light.Sample{..sample(),position:r.point(4f64,0f64,0f64),restPosition:Some(r.point(-1f64,0f64,0f64))};
    let shadow=light.shade(plan,plan.defaultId,receiver,fn(i,p,n)=>1f64);
    let dark=f.hex(shadow.color);
    let neutral=swatch(plan,0f64,1f64);
    let bright=swatch(plan,1f64,1f64);
    return dark==0x253742 && neutral==0xb97652 && bright==0xf5cc8b && swatch(plan,1f64,0f64)==dark &&
        swatch(plan,1f64,0.8f64)==neutral && swatch(plan,1f64,0.5f64)==dark;
}

// Reference values from the linear CPU path in ee23e527. The light
// callback deliberately uses the light index, world point and shadow normal.
fn visible(i:u32,p:r.Point,n:r.Point)->f64 {
    return r.sat(0.61f64+f64_from_u32(i)*0.21f64-p.x*0.45f64+n.x*0.12f64);
}
fn detailed(plan:pbr.Plan,q:light.Sample)->light.Output {
    return light.shade(plan,1,q,fn(i,p,n)=>visible(i,p,n));
}
fn studio(material:String,extra:String)->String {
    let head=string_concat("{\"materials\":{\"test\":",material);
    let lamps="},\"lights\":[{\"direction\":[2,3,4],\"intensity\":1.23,\"color\":[0.7,0.28,0.33],\"shadows\":true,\"filter\":2,\"mapSize\":1024,\"bias\":10},{\"direction\":[-0.1,0.3,1],\"color\":\"#c38777\",\"intensity\":0.73},{\"direction\":[0,-1,0],\"intensity\":0.25},{\"direction\":[1,0.1,-0.3],\"intensity\":1.2}],\"environment\":{\"intensity\":0.55},\"exposure\":1.6,\"specularSampling\":true";
    let definition=string_concat(string_concat(head,lamps),string_concat(extra,"}"));
    return definition;
}
fn enamel(extra:String)->String {
    let channels="{\"baseColor\":\"#346a9c\",\"roughness\":0.34,\"metalness\":0.65,\"anisotropy\":-0.9,\"ior\":2.13,\"emission\":\"#041013\",\"emissionStrength\":0.28,\"coating\":{\"weight\":0.49,\"roughness\":0.23}";
    let material=string_concat(channels,string_concat(extra,"}"));
    return studio(material,"");
}
fn detail()->light.Sample {
    let q=light.sample(r.point(0.55f64,0.2f64,0.7f64),r.point(0.27f64,-0.13f64,0f64),
        r.point(0.2f64,0.3f64,-0.9f64),r.point(0.1f64,-0.1f64,0.9f64));
    return light.Sample{..q,shadowNormal:r.point(1f64,0f64,0f64),tangent:Some(r.point(0.6f64,-0.7f64,0.2f64)),
        roughness:Some(0.24f64),coating:Some(0.48f64),metalness:Some(0.6f64),emission:r.point(0.001f64,0.002f64,0.003f64)};
}
fn painted()->light.Sample {
    let row=[15f64,0.6f64,0.9f64,1.2f64,-79f64,0.7f64,0.51f64,0.55f64,0.45f64,0.18f64,0.01f64,0.01f64,0.01f64];
    return light.Sample{..detail(),paintedFinish:row,finishEmission:r.point(0.02f64,0.01f64,0.03f64)};
}
fn sampled()->light.Sample {
    let a=light.Tap{..tap(),coverage:0.73f64,normal:r.point(0.1f64,0.2f64,0.96f64),position:r.point(0.1f64,0.13f64,0f64)};
    let b=light.Tap{..tap(),coverage:0.27f64,normal:r.point(-0.2f64,0.35f64,0.8f64),view:r.point(0.3f64,0.18f64,0.5f64),
        shadowNormal:r.point(0.8f64,0.1f64,0.35f64)};
    return light.Sample{..painted(),highlightSamples:Some([Some(tap()),Some(a),Some(b),None])};
}
fn test_anisotropy_coating_and_painted_hue_have_distinct_linear_outputs()->Bool {
    let definition=enamel("");
    let plan=f.load(definition);
    let raw=light.shade(plan,1,detail(),fn(i,p,n)=>visible(i,p,n));
    let styled=detailed(plan,painted());
    return f.near(raw.color,r.point(0.1665567940024515f64,0.22467825114862844f64,0.32012462138177783f64)) &&
        f.near(raw.directSpecular,r.point(0.0017812141753285782f64,0.0014476325249890628f64,0.002245951507975615f64)) &&
        f.near(styled.color,r.point(0.27285965546963153f64,0.36597776840148355f64,0.3208250288890413f64)) &&
        f.near(styled.directSpecular,r.point(0.006056700620283294f64,0.01187174020259923f64,0.0028317333048140402f64));
}
fn test_sampled_lobes_spread_and_shadow_normal_visibility_are_per_tap()->Bool {
    let definition=enamel(",\"lightingRamp\":{\"stops\":[[0.12,[0.6,0.3,0.2]],[1,\"#b9d084\"]],\"interpolation\":\"smooth\",\"weights\":[0.5,0.8]},\"wrap\":1,\"highlight\":{\"lightingRamp\":{\"stops\":[[0.12,[0.6,0.3,0.2]],[1,\"#b9d084\"]],\"interpolation\":\"bezier\",\"weights\":[0,0.8]},\"strength\":0.7},\"rampStrength\":0.8");
    let plan=f.load(definition);
    let shaded=light.shade(plan,1,sampled(),fn(i,p,n)=>visible(i,p,n));
    let bypass=detailed(plan,light.Sample{..sampled(),receiveShadow:false});
    return f.near(shaded.color,r.point(0.4062166361709543f64,0.33677606362122403f64,0.4294514454448464f64)) &&
        f.near(shaded.directSpecular,r.point(0.009089205547051083f64,0.009280534241585054f64,0.0030729525640728964f64)) &&
        f.near(bypass.color,r.point(0.42578482585145994f64,0.3569920777832053f64,0.42937150044426253f64)) &&
        f.near(bypass.directSpecular,r.point(0.012923500668644124f64,0.012266011755789286f64,0.004205361858505566f64));
}
fn test_projected_base_coat_and_emission_precede_painted_finish()->Bool {
    let definition=studio("{}",",\"projections\":[{\"material\":\"test\",\"origin\":[-1,-1,0],\"u\":[2,0,0],\"v\":[0,2,0],\"reach\":0.2,\"feather\":0.5,\"opacity\":0.25,\"channels\":{\"baseColor\":\"#231249\",\"roughness\":0.05,\"metalness\":0.9,\"coating\":0.8,\"emission\":[0.1,0.2,0.3]}},{\"material\":\"test\",\"origin\":[-1,-1,0],\"u\":[2.2,0.5,0],\"v\":[0,2,0],\"reach\":0.2,\"feather\":0.5,\"opacity\":0.3,\"channels\":{\"baseColor\":\"#337dfd\",\"metalness\":0.45}}]");
    let plan=f.load(definition);
    let raw=light.shade(plan,1,detail(),fn(i,p,n)=>visible(i,p,n));
    let shaded=light.shade(plan,1,sampled(),fn(i,p,n)=>visible(i,p,n));
    return f.near(raw.color,r.point(0.2620721568642908f64,0.18508830725602368f64,0.3827963188695036f64)) &&
        f.near(shaded.color,r.point(0.2953986655609502f64,0.4081284507675509f64,0.4642237518585312f64)) &&
        f.near(shaded.directSpecular,r.point(0.008744019412932057f64,0.012646304945820495f64,0.009634696446488462f64));
}
fn test_subpixel_highlights_are_exposure_capped_and_center_lobes_are_not()->Bool {
    let plan=f.load("{\"materials\":{\"mirror\":{\"roughness\":0,\"metalness\":1}},\"default\":\"mirror\",\"lights\":[{\"direction\":[0,0,1],\"intensity\":16}],\"exposure\":2,\"specularSampling\":true}");
    let t:Option<light.Tap>=Some(tap());
    let full=covered(plan,[t,t,t,t]);
    let quarter=covered(plan,[t,None,None,None]);
    let center=light.shade(plan,plan.defaultId,sample(),fn(i,p,n)=>1f64);
    let off=pbr.Plan{..plan,specularSampling:false};
    return full.directSpecular==r.scale(white(),0.5f64) && quarter.directSpecular==r.scale(white(),0.125f64) &&
        center.directSpecular.x>1000f64 && covered(off,[None,None,None,None])==center;
}
