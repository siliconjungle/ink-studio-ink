module Studio.DioramaLightingTest;
import "std:json" as j;
import "../src/diorama_lighting.ink" as light;
import "../src/diorama_style.ink" as style;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_references.ink" as refs;
import "../src/portauthor_data_text.ink" as text;

fn read(t:String)->j.Json {return text.parse(t).fold(fn(v)=>v,fn(e)=>j.null());}
fn first(values:j.Json)->j.Json {return refs.items(values).at_or(0,j.null());}
fn finish(s:Result<style.Style,String>)->j.Json {return s.fold(fn(t)=>t.finish,fn(e)=>j.null());}
fn here(raw:String)->Result<style.Style,String> {return light.assemblyLighting(read(raw));}
fn test_assembly_overrides_zero_light_and_preserves_explicit_disabled_look()->Bool {
    let spec=read("{\"style\":{\"extends\":\"ember\",\"amb\":0.8,\"sun\":[0,0,1],\"finish\":{\"detail\":19}},\"light\":{\"amb\":0,\"sky\":0},\"finish\":{\"look\":false,\"detail\":11},\"environmentPreset\":false}");
    let a=light.assemblyLighting(spec);
    return a.fold(fn(s)=>s.sky==Some(j.number("0")) && s.amb==Some(j.number("0")) && s.sun==read("[0,0,1]") &&
        s.finish==read("{\"detail\":11,\"dither\":0.3,\"look\":false}"),fn(e)=>false);
}
// Portable environment fixture from tests/environment-packs.test.js.
fn shoreSettings()->j.Json {
    let profiles=read("{\"dawn\":{\"horizon\":\"#7bb1b9\",\"zenith\":\"#486780\",\"ground\":\"#21495e\",\"sunStrength\":0,\"rain\":0,\"windX\":0.2,\"fogDensity\":0},\"dusk\":{\"horizon\":\"#d38a73\",\"zenith\":\"#503b61\",\"ground\":\"#283246\",\"sunStrength\":0,\"rain\":0.16,\"windX\":0.5,\"fogDensity\":0.8},\"squall\":{\"rain\":1,\"windX\":1.5,\"fogDensity\":2}}");
    let clock=read("{\"sequences\":{\"crossing\":{\"duration\":4,\"keys\":[{\"at\":0,\"profile\":\"dawn\"},{\"at\":2,\"profile\":\"dusk\"}]}},\"tracks\":[{\"id\":\"clock\",\"sequence\":\"crossing\"}]}");
    let sky=d.overlay(clock,[d.member("profiles",profiles)]);
    let weather=read("{\"fogVolumes\":[\"haze\"],\"fronts\":[{\"id\":\"squall\",\"profile\":\"squall\",\"radius\":5,\"route\":[{\"at\":0,\"xz\":[-9,0]},{\"at\":2,\"xz\":[0,0]}]}]}");
    let effects=read("{\"atmosphere\":[{\"id\":\"haze\",\"type\":\"fog\",\"color\":\"#b5c0bb\",\"density\":0.09,\"near\":2,\"far\":15,\"bottom\":-2,\"top\":0.08}],\"cloudField\":{\"recipe\":\"coastal-stratus\",\"resolution\":[6,6],\"bounds\":{\"min\":[-30,-32],\"max\":[30,-6]}},\"liveSun\":false,\"skyReflections\":\"scene\"}");
    let look=read("{\"horizonBands\":{\"camera\":{\"yaw\":[0,360],\"pitch\":[-90,90]},\"bands\":[{\"id\":\"coast\",\"radius\":70,\"height\":[-19,4],\"image\":{\"asset\":\"art/headland\",\"revision\":1}}]},\"artDirection\":{\"atmosphereBands\":5}}");
    return d.overlay(effects,[d.member("skyEnvironment",sky),d.member("weatherBinding",weather),d.member("look",look)]);
}
fn packs()->List<j.Json> {
    let shore=read("{\"format\":\"ink-studio/asset-pack\",\"version\":1,\"id\":\"shore\",\"revision\":1,\"title\":\"shore\"}");
    let preset=read("{\"id\":\"shore/watch\",\"label\":\"Shore\"}");
    let env=d.overlay(preset,[d.member("settings",shoreSettings())]);
    let art=read("{\"format\":\"ink-studio/asset-pack\",\"version\":1,\"id\":\"art\",\"revision\":1,\"title\":\"art\",\"environmentImages\":[{\"id\":\"art/headland\",\"width\":2,\"height\":1,\"pixels\":[72,106,128,255,104,138,154,255]}]}");
    return [d.overlay(shore,[d.member("environments",j.array([env]))]),art];
}
fn coast()->j.Json {
    let scene=read("{\"id\":\"coast\",\"name\":\"Coast\",\"camera\":{\"target\":[0,0.35,0],\"dist\":7,\"pitch\":0.05,\"yaw\":0},\"environmentPreset\":{\"asset\":\"shore/watch\",\"revision\":1},\"finish\":{\"cloudField\":false},\"solids\":[{\"kind\":\"box\",\"at\":[0,0,0],\"half\":[0.3,0.3,0.3],\"mat\":\"stone\"}]}");
    return d.overlay(scene,[d.member("assetPacks",j.array(packs()))]);
}
fn test_coast_retains_environment_identity_with_the_scene_cloud_override()->Bool {
    let out=finish(light.assemblyLighting(coast()));
    let identity=d.get(out,"environmentSource");
    let image=first(d.get(identity,"images"));
    return d.get(out,"cloudField")==j.boolean(false) && d.number(d.get(identity,"revision"))==1f64 &&
        d.text(identity,"id")=="shore/watch" && d.text(image,"pack")=="art" && d.text(image,"id")=="art/headland" &&
        d.text(out,"skyReflections")=="scene";
}
fn test_horizon_band_resolves_the_installed_rgba_image()->Bool {
    let spec=j.object([d.member("assetPacks",j.array(packs())),d.member("environmentPreset",j.text("shore/watch"))]);
    let out=finish(light.assemblyLighting(spec));
    let horizon=d.get(d.get(out,"look"),"horizonBands");
    let image=d.get(first(d.get(horizon,"bands")),"image");
    let red=d.number(first(d.get(image,"pixels")));
    return red==72f64 && d.get(image,"pixels")==read("[72,106,128,255,104,138,154,255]") &&
        d.number(d.get(image,"width"))==2f64 && !d.has(image,"asset");
}
fn test_preset_overrides_merge_profile_maps_and_replace_authored_lists()->Bool {
    let patch=read("{\"asset\":\"shore/watch\",\"revision\":1,\"overrides\":{\"skyEnvironment\":{\"profiles\":{\"dusk\":{\"horizon\":\"#ab5169\"}}},\"atmosphere\":[],\"weatherBinding\":{\"fronts\":[]},\"cloudField\":false,\"look\":{\"artDirection\":{\"atmosphereBands\":3}}}}");
    let spec=j.object([d.member("assetPacks",j.array(packs())),d.member("environmentPreset",patch)]);
    let changed=finish(light.assemblyLighting(spec));
    let sky=d.get(changed,"skyEnvironment");
    let dusk=d.get(d.get(sky,"profiles"),"dusk");
    return d.text(dusk,"horizon")=="#ab5169" && d.text(dusk,"ground")=="#283246" &&
        d.text(first(d.get(sky,"tracks")),"sequence")=="crossing" && d.get(changed,"atmosphere")==j.array([]) &&
        d.get(d.get(changed,"weatherBinding"),"fronts")==j.array([]) &&
        d.number(d.get(d.get(d.get(changed,"look"),"artDirection"),"atmosphereBands"))==3f64;
}
fn test_disabled_look_suppresses_bound_images_and_retains_the_light_settings()->Bool {
    let spec=d.overlay(coast(),[d.member("finish",read("{\"look\":false,\"skyReflections\":\"material\"}"))]);
    let out=finish(light.assemblyLighting(spec));
    return d.get(out,"look")==j.boolean(false) && d.text(out,"skyReflections")=="material" &&
        d.get(d.get(out,"environmentSource"),"images")==j.array([]);
}
fn test_bad_binding_missing_preset_and_pack_revision_are_rejected()->Bool {
    let spec=d.overlay(coast(),[d.member("environmentPreset",read("{\"asset\":\"shore/watch\",\"revision\":2}"))]);
    return light.assemblyLighting(spec)==Err("Environment preset shore/watch requires pack revision 2, installed 1") &&
        here("{\"assetPacks\":false}")==Err("Expected an array of asset packs") &&
        here("{\"environmentPreset\":\"missing/watch\"}")==Err("Unknown environment preset: missing/watch") &&
        here("{\"environmentPreset\":{\"asset\":\"bad\"}}")==Err("An environment binding needs an asset ID and optional positive pack revision");
}
