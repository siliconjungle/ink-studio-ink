module Studio.DioramaStyleTest;
import "../src/diorama_style.ink" as s;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_assets.ink" as assets;
import "../src/portauthor_data_text.ink" as text;
import "std:json" as j;

fn read(t:String)->j.Json {return text.parse(t).fold(fn(v)=>v,fn(e)=>j.null());}
fn select(t:String)->Result<s.Materials,String> {return s.sceneMaterials(read(t));}
fn values(m:s.Materials,key:String)->List<f64> {return assets.numbers(d.get(m.roles,key));}
fn selected(m:s.Materials,size:u32,first:f64,last:f64)->Bool {
    let palette=assets.numbers(m.palette);
    return length(palette)==size && palette.at_or(0,0f64)==first && palette.at_or(size-1,0f64)==last &&
        d.fields(m.roles).map(fn(row)=>row.key)==s.roles();
}
fn test_presets_keep_all_ramp_names_indices_and_repeated_swatches()->Bool {
    let slate=s.sceneMaterials(j.object([]));
    let moss=s.sceneMaterials(read("{\"style\":\"moss\"}"));
    let ember=s.sceneMaterials(read("{\"style\":\"ember\"}"));
    return slate.fold(fn(m)=>selected(m,30,460811f64,14729312f64) && values(m,"metal")==[27f64,28f64,29f64,29f64],fn(e)=>false) &&
        moss.fold(fn(m)=>selected(m,8,725268f64,16737396f64) && values(m,"water")==[5f64,5f64,6f64],fn(e)=>false) &&
        ember.fold(fn(m)=>selected(m,22,788232f64,14722624f64) && values(m,"wood")==[2f64,19f64,19f64,20f64],fn(e)=>false);
}
fn test_material_overrides_replace_whole_ramps_without_reindexing_other_roles()->Bool {
    let spec=read("{\"style\":{\"extends\":\"slate\",\"palette\":[1,2],\"roles\":{\"gold\":[0],\"bone\":[1,0]}},\"palette\":[31,32,33],\"roles\":{\"bone\":[2]}}");
    let a=s.sceneMaterials(spec);
    let b=select("{\"style\":\"slate\"}");
    return a.fold(fn(m)=>m.palette==read("[31,32,33]") && values(m,"gold")==[0f64] && values(m,"bone")==[2f64] &&
        values(m,"glow")==[18f64,19f64],fn(e)=>false) &&
        b.fold(fn(m)=>!d.has(m.roles,"gold") && values(m,"bone")==[4f64,5f64,6f64,6f64],fn(e)=>false);
}
fn test_look_is_shallow_and_explicit_false_or_null_remains_distinct_from_absent()->Bool {
    let source=read("{\"style\":{\"extends\":\"ember\",\"finish\":{\"look\":{\"ink\":true,\"pixel\":false}}},\"finish\":{\"look\":{\"pixel\":true}}}");
    return s.sceneLook(source)==Ok(Some(read("{\"pixel\":true}"))) && s.sceneLook(j.object([]))==Ok(None) &&
        s.sceneLook(read("{\"finish\":{\"look\":false}}"))==Ok(Some(j.boolean(false))) &&
        s.sceneLook(read("{\"finish\":{\"look\":null}}"))==Ok(Some(j.null()));
}
fn test_unknown_styles_and_missing_inline_palette_follow_the_original_failure_modes()->Bool {
    let spec=read("{\"style\":\"coal\"}");
    let gap="Cannot read properties of undefined (reading 'slice')";
    return s.sceneLook(spec)==Ok(None) &&
        s.sceneMaterials(spec)==Err("Cannot destructure property 'palette' of 'styleOf(...)' as it is null.") &&
        s.sceneMaterials(read("{\"style\":{}}"))==Err(gap) &&
        s.sceneLook(read("{\"style\":{\"roles\":{}}}"))==Err(gap);
}
fn test_custom_registered_style_uses_the_default_sun_and_no_invented_light_values()->Bool {
    let registry=read("{\"paper\":{\"palette\":[0,16777215],\"roles\":{\"line\":[0]},\"finish\":{\"detail\":5}}}");
    let source=read("{\"style\":{\"extends\":\"paper\",\"sky\":0},\"finish\":{\"dither\":0}}");
    let out=s.styleOf(source,registry);
    return out.fold(fn(v)=>v.fold(fn(t)=>t.amb==None && t.sky==Some(j.number("0")) &&
        t.sun==read("[-0.5,0.8,0.45]") && t.finish==read("{\"detail\":5,\"dither\":0}"),fn(u)=>false),fn(e)=>false);
}
