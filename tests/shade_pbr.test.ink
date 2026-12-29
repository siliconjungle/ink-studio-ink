module Studio.ShadePbrTests;

import "std:json" as j;
import "../src/rig.ink" as r;
import "../src/shade_pbr.ink" as pbr;
import "../src/shade_pbr_ramps.ink" as ramps;
import "../src/shade_bands.ink" as bands;
import "../src/render_effect_ramp.ink" as light;
import "../src/render_stage_select.ink" as targets;
import "../src/render_shadow_art.ink" as art;
import "../src/portauthor_document.ink" as doc;
import "shade_pbr_fixture.ink" as f;

fn invalid(text:String)->Bool {return pbr.prepare(f.json(text),None,pbr.options()).fold(fn(q)=>false,fn(e)=>true);}
fn checked(m:pbr.Material)->Bool {
    let v=m.values;
    return v.base==[] && v.roughness== -1f64 && v.metalness== -1f64 && v.coat== -1f64 &&
        f.close(v.f0,0.04f64) && v.anisotropy==0f64 && v.coatRoughness==0.18f64 &&
        v.emission==[0f64,0f64,0f64] && v.highlightWeight==0f64 && v.threshold==0.25f64 &&
        m.rampStrength==1f64 && m.wrap==0f64;
}
fn lamp(l:pbr.Light)->Bool {
    return l.direction==r.point(0.6f64,0.8f64,0f64) && l.color.z==0.5f64 && f.close(l.color.x,0.10793025005694963f64) &&
        l.shadows && l.mapSize==256 && l.filter==1 && l.bias==0.02f64 && l.rampIntensity==0.5f64;
}
fn test_defaults_are_linear_and_empty_recipes_disable_cleanly()->Bool {
    let definition=f.json("{\"materials\":{\"plain\":{}},\"lights\":[{\"direction\":[3,4,0],\"intensity\":0.5,\"color\":\"#8080ff\",\"shadows\":true}]}");
    let plan=f.plan(pbr.prepare(definition,None,pbr.options()));
    return pbr.prepare(j.null(),None,pbr.options())==Ok(None) && pbr.prepare(j.boolean(false),None,pbr.options())==Ok(None) &&
        plan.names==["plain"] && plan.exposure==1f64 && plan.environment.intensity==0.45f64 && !plan.specularSampling &&
        f.near(plan.environment.sky,r.point(0.39675523072562685f64,0.5332764040105052f64,0.8631572134541023f64)) &&
        f.close(plan.environment.horizon.x,0.2961382707983211f64) && f.close(plan.environment.ground.z,0.07818742180518633f64) &&
        pbr.materialAt(plan,1).fold(fn(m)=>checked(m),fn(e)=>false) && pbr.surface(plan,None)==0 &&
        length(plan.lights.filter(fn(l)=>lamp(l)))==1;
}
fn test_last_matching_rule_wins_for_surface_tags_media_and_numeric_ids()->Bool {
    let definition=f.json("{\"materials\":{\"shell\":{},\"10\":{},\"2\":{},\"ink\":{}},\"default\":\"shell\",\"bindings\":[{\"select\":{\"material\":\"alloy\"},\"material\":\"10\"},{\"select\":{\"object\":\"badge\",\"entity\":\"badge\",\"part\":\"rim\",\"surface\":\"front\"},\"material\":\"ink\"},{\"select\":{\"prefab\":\"badge\",\"tag\":\"hot\",\"object\":7,\"mediumKind\":\"glass\",\"medium\":\"pool\"},\"material\":\"2\"}]}");
    let plan=f.plan(pbr.prepare(definition,None,pbr.options()));
    let tag=art.Target{..art.target(),object:art.Label.Id(7f64),tags:["hot"],prefabs:["badge"]};
    let target=targets.Name{target:tag,medium:targets.Medium{name:"pool",kind:"glass"}};
    return plan.names==["2","10","shell","ink"] && pbr.surface(plan,None)==3 &&
        pbr.surface(plan,Some(f.chart("badge","alloy","rim","front")))==4 &&
        pbr.surface(plan,Some(f.chart("badge","alloy","solid","front")))==2 && pbr.resolve(plan,target)==1 &&
        pbr.resolve(plan,targets.Name{..target,medium:targets.unnamed()})==3;
}
fn test_portable_overrides_keep_an_explicit_false_and_clear_lights()->Bool {
    let raw=doc.overlay(f.cobalt(),[doc.member("specularSampling",j.boolean(true))]);
    let off=pbr.Options{..pbr.options(),specularSampling:Some(false)};
    let plan=f.plan(pbr.prepare(raw,Some(j.array([])),off));
    let bad=doc.overlay(raw,[doc.member("specularSampling",j.text("on"))]);
    let unknown=doc.overlay(raw,[doc.member("default",j.text("unknown"))]);
    return plan.specularSampling==false && plan.defaultId==1 && length(plan.lights)==0 &&
        pbr.prepare(bad,None,pbr.options())==Err("PBR specularSampling needs a boolean") &&
        pbr.prepare(unknown,None,pbr.options())==Err("Unknown PBR material: unknown") &&
        f.plan(pbr.prepare(raw,None,pbr.options())).specularSampling;
}
fn test_finish_applies_projections_to_the_right_receiver_and_depth()->Bool {
    let plan=f.plan(pbr.prepare(f.alloy(),None,pbr.options()));
    let inside=r.point(0f64,0.2f64,0f64);
    let stored=pbr.Finish{roughness:Some(0.46f64),metalness:Some(1f64)};
    let painted=pbr.Finish{roughness:Some(0.8f64),metalness:Some(0f64)};
    let inherited=pbr.Finish{roughness:Some(0.2f64),metalness:Some(0.7f64)};
    let missing=pbr.Finish{roughness:None,metalness:None};
    return pbr.surface(plan,Some(f.chart("plate","alloy","","")))==1 && pbr.surface(plan,Some(f.chart("plate","texel","","")))==2 &&
        pbr.finish(Some(plan),1,inside,None,None)==painted && pbr.finish(Some(plan),1,r.zero(),None,None)==stored &&
        pbr.finish(Some(plan),1,r.point(0f64,0.2f64,0.681f64),None,None)==stored &&
        pbr.finish(Some(plan),2,inside,inherited.roughness,inherited.metalness)==inherited &&
        pbr.finish(None,1,inside,inherited.roughness,inherited.metalness)==inherited &&
        pbr.finish(Some(plan),0,inside,None,None)==missing && pbr.finish(Some(plan),3,inside,None,None)==missing;
}
fn test_projection_dual_basis_feather_and_order()->Bool {
    let plan=f.load("{\"materials\":{\"x\":{}},\"projections\":[{\"origin\":[0,0,0],\"u\":[2,0,0],\"v\":[1,1,0],\"feather\":0.25,\"opacity\":0.5,\"channels\":{\"roughness\":1,\"metalness\":1}},{\"origin\":[0,0,0],\"u\":[2,0,0],\"v\":[1,1,0],\"feather\":0,\"opacity\":0.5,\"channels\":{\"roughness\":0}}]}");
    let edge=pbr.finish(Some(plan),1,r.point(0.75f64,0.5f64,0f64),Some(0f64),None);
    let inside=pbr.finish(Some(plan),1,r.point(1.5f64,0.5f64,0.1f64),Some(0f64),None);
    let out=pbr.finish(Some(plan),1,r.point(0.1f64,0.9f64,0f64),None,None);
    return edge.roughness==Some(0.125f64) && edge.metalness==Some(0.25f64) &&
        inside.roughness==Some(0.25f64) && inside.metalness==Some(0.5f64) &&
        out.roughness==Some(0.45f64) && out.metalness==Some(0f64);
}
fn test_rejects_nonportable_names_lights_materials_and_degenerate_spans()->Bool {
    return pbr.prepare(f.json("{\"materials\":{}}"),None,pbr.options())==Err("PBR needs one to 16 named materials") &&
        invalid("{\"materials\":{\"x\":{\"baseColor\":16711680}}}") && invalid("{\"materials\":{\"x\":{\"baseColor\":[0,1,1.1]}}}") &&
        invalid("{\"materials\":{\"x\":{\"ior\":0.99}}}") && invalid("{\"materials\":{\"x\":{\"roughness\":null}}}") &&
        invalid("{\"materials\":{\"x\":{\"coating\":{\"weight\":1.01}}}}") && invalid("{\"materials\":{\"x\":{\"emission\":\"#ffffff\",\"emissionStrength\":65}}}") &&
        invalid("{\"materials\":{\"x\":{}},\"lights\":[{\"direction\":[0,0,1e-8]}]}") &&
        invalid("{\"materials\":{\"x\":{}},\"lights\":[{\"direction\":[0,0,1],\"mapSize\":31}]}") &&
        invalid("{\"materials\":{\"x\":{}},\"lights\":[{\"direction\":[0,0,1],\"filter\":0.5}]}") &&
        invalid("{\"materials\":{\"x\":{}},\"bindings\":[{\"material\":\"x\",\"select\":{\"tag\":\" \"}}]}") &&
        invalid("{\"materials\":{\"x\":{}},\"projections\":[{\"origin\":[0,0,0],\"u\":[1,0,0],\"v\":[-1,0,0]}]}");
}

fn diffuse(plan:pbr.Plan)->Option<light.Ramp> {
    return pbr.materialAt(plan,1).fold(fn(m)=>m.ramps.diffuse,fn(e)=>None);
}
fn tint(plan:pbr.Plan,at:f64)->r.Point {
    return diffuse(plan).fold(fn(path)=>light.response(path,at).rgb,fn(e)=>r.zero());
}
fn test_original_palette_role_step_ramp_and_inactive_highlight_guards()->Bool {
    let source=f.ramp();
    let plan=f.plan(pbr.prepare(source,Some(j.array([])),f.sea()));
    let mode=diffuse(plan).fold(fn(path)=>ramps.mode(path),fn(e)=>"");
    let weight=diffuse(plan).fold(fn(path)=>light.response(path,0.26f64).amount,fn(e)=>0f64);
    let invalidWeights=f.json("{\"materials\":{\"alloy\":{\"highlight\":{\"lightingRamp\":{\"stops\":[[0,\"#154630\"],[0.27,\"#56ba9a\"],[1,\"#d8ffcc\"]],\"interpolation\":\"smooth\",\"weights\":[0.1,0.5,1]}}}}}");
    return mode=="step" && weight==0.92f64 && f.hex(tint(plan,0.259f64))==0x15262f && f.hex(tint(plan,0.26f64))==0x24454e &&
        pbr.prepare(source,None,pbr.options())==Err("Lighting ramp needs a palette role with at least two swatches") &&
        pbr.prepare(invalidWeights,Some(j.array([])),f.sea())==Err("Lighting ramp must give zero weight to an inactive highlight");
}
fn test_aliases_and_named_finish_overrides()->Bool {
    let raw=f.json("{\"materials\":{\"alloy\":{\"paletteRoles\":{\"cool\":\"sea\"},\"lightingRamp\":{\"role\":\"cool\",\"positions\":[0,0.26,0.68,1],\"interpolation\":\"step\",\"weights\":[1,0.92,0.96,1]}}}}");
    let plan=f.plan(pbr.prepare(raw,Some(j.array([])),f.sea()));
    let override=f.json("{\"alloy\":{\"diffuse\":{\"stops\":[[0,\"#9b0939\"],[1,\"#ec475e\"]],\"interpolation\":\"linear\"}}}");
    let changed=f.plan(pbr.prepare(raw,None,pbr.Options{..f.sea(),surfaceLightRamps:Some(override)}));
    let bad=f.json("{\"unused\":{\"diffuse\":{\"stops\":[[0,0],[1,1]]}}}");
    let config=pbr.Options{..f.sea(),surfaceLightRamps:Some(bad)};
    return f.hex(tint(plan,1f64))==0xc6e4cf && f.hex(tint(changed,1f64))==0xec475e && f.hex(tint(changed,0f64))==0x9b0939 &&
        pbr.prepare(raw,None,config)==Err("Surface ramp overrides need explicit hex or RGB light ramp stops") &&
        invalid("{\"materials\":{\"x\":{\"lightingRamp\":{\"stops\":[[1,\"#888888\"],[0,\"#123456\"]]}}}}") &&
        invalid("{\"materials\":{\"x\":{\"lightingRamp\":{\"role\":\"colors\",\"stops\":[]}}}}");
}
fn strokes(plan:pbr.Plan)->List<bands.Stroke> {
    return pbr.materialAt(plan,1).fold(fn(m)=>m.ramps.marks,fn(e)=>[]);
}
fn test_rest_space_bands_can_be_bypassed_but_invalid_brushes_still_fail()->Bool {
    let options=pbr.Options{..pbr.options(),paintShadowBands:false};
    let plan=f.plan(pbr.prepare(f.band(),None,pbr.options()));
    let bypass=f.plan(pbr.prepare(f.band(),Some(j.array([])),options));
    let noRamp=f.json("{\"materials\":{\"alloy\":{\"shadowBand\":{\"strokes\":[]}}}}");
    let broken=f.json("{\"materials\":{\"alloy\":{\"lightingRamp\":{\"stops\":[[0,\"#000000\"],[1,\"#ffffff\"]]},\"shadowBand\":{\"strokes\":[{\"radius\":0,\"points\":[[0,0,0]],\"bias\":1}]}}}}");
    return bypass.hasBands==false && length(bypass.materials)==1 && plan.hasBands &&
        bands.read(strokes(plan),r.point(-1f64,0f64,0f64))==0.3f64 && bands.read(strokes(plan),r.point(1f64,0f64,0f64))== -0.3f64 &&
        bands.read(strokes(plan),r.point(1.5f64,0f64,0f64))==0f64 && length(strokes(bypass))==0 &&
        pbr.prepare(noRamp,None,pbr.options())==Err("Shadow band needs an ordered stroke list on a diffuse lighting ramp") &&
        pbr.prepare(broken,None,options).fold(fn(valid)=>false,fn(issue)=>true);
}
fn test_ordered_soft_strokes_mix_along_segments()->Bool {
    let input=f.json("[{\"points\":[[-2,0,0],[2,0,0]],\"radius\":2,\"softness\":0,\"bias\":0.5},{\"points\":[[0,0,0]],\"radius\":1,\"softness\":0.5,\"bias\":-0.5}]");
    let marks=bands.prepare(input,true).fold(fn(ms)=>ms,fn(e)=>[]);
    return bands.read(marks,r.point(0f64,0f64,0f64))== -0.5f64 && bands.read(marks,r.point(0f64,0.75f64,0f64))==0f64 &&
        bands.read(marks,r.point(0f64,1f64,0f64))==0.5f64 && bands.read(marks,r.point(-3f64,0f64,0f64))==0.5f64 &&
        bands.read(marks,r.point(-4f64,0f64,0f64))==0f64 &&
        bands.prepare(j.array(buffer_fill(257,j.null()).freeze()),false)==Err("Surface paint needs a list of up to 256 strokes");
}
fn test_exact_capacity_and_disabled_black_lights()->Bool {
    let rows=buffer_fill(16,j.null()).freeze().map_indexed(fn(i)=>fn(item)=>doc.member(doc.token(f64_from_u32(i)),j.object([])));
    let dark=f.json("{\"direction\":[0,1,0],\"color\":\"#000000\",\"shadows\":true,\"mapSize\":32,\"filter\":2,\"bias\":10}");
    let raw=j.object([doc.member("materials",j.object(rows)),doc.member("lights",j.array(buffer_fill(4,dark).freeze()))]);
    let plan=f.plan(pbr.prepare(raw,None,pbr.options()));
    let tooMany=doc.overlay(raw,[doc.member("materials",j.object(rows.concat([doc.member("x",j.object([]))])))]);
    let tooManyLights:Option<j.Json>=Some(j.array(buffer_fill(5,dark).freeze()));
    return length(plan.materials)==16 && length(plan.lights)==4 && length(plan.lights.filter(fn(entry)=>entry.shadows))==0 &&
        pbr.prepare(tooMany,None,pbr.options())==Err("PBR needs one to 16 named materials") &&
        pbr.prepare(raw,tooManyLights,pbr.options())==Err("PBR lights supports up to 4 entries") &&
        pbr.prepare(doc.overlay(raw,[doc.member("projections",j.array(buffer_fill(9,j.null()).freeze()))]),None,pbr.options())==Err("PBR projections supports up to 8 entries");
}

fn spectrum(count:u32)->j.Json {
    let rows=buffer_fill(count,j.null()).freeze().map_indexed(fn(i)=>fn(q)=>
        j.array([j.number(doc.token(f64_from_u32(i)/f64_from_u32(count-1))),j.text("#0daacc")]));
    let curve=j.object([doc.member("stops",j.array(rows)),doc.member("interpolation",j.text("bezier"))]);
    let raw=j.object([doc.member("lightingRamp",curve)]);
    return j.object([doc.member("materials",j.object([doc.member("ink",raw)]))]);
}
fn test_two_hundred_fifty_six_stops_and_nested_invalid_parameters()->Bool {
    let plan=f.plan(pbr.prepare(spectrum(256),None,pbr.options()));
    let stops=diffuse(plan).fold(fn(path)=>ramps.positions(path),fn(e)=>[]);
    let high=f.json("{\"materials\":{\"test\":{\"highlight\":{\"threshold\":65}}}}");
    return length(stops)==256 && stops.at_or(255,0f64)==1f64 && f.hex(tint(plan,0.3f64))==0x0daacc &&
        pbr.prepare(spectrum(257),None,pbr.options()).fold(fn(ok)=>false,fn(e)=>true) &&
        pbr.prepare(high,None,pbr.options())==Err("Highlight threshold must be between 0 and 64") &&
        invalid("{\"materials\":{\"x\":{\"lightingRamp\":{\"stops\":[[0,\"#111111\"],[0,\"#222222\"]]}}}}") &&
        invalid("{\"materials\":{\"x\":{\"paletteRoles\":{\"bad\":\"no such role\"}}}}");
}
