module Studio.RenderRelightSelectTests;

import "std:json" as j;
import "../src/render_shadow_art.ink" as art;
import "../src/render_stage_scene.ink" as scene;
import "../src/render_relight_settings.ink" as rig;
import "render_material_fixture.ink" as f;

fn stage(raw:j.Json)->Option<art.Rule> {
    let stack=j.object([f.text("name","Wash"),f.member("steps",j.array([]))]);
    let item=j.object([f.text("stage","lit"),f.member("stack",stack),f.member("select",raw)]);
    return scene.bind(item,0).fold(fn(x)=>x.selector,fn(error)=>None);
}
fn relight(raw:j.Json)->Option<art.Rule> {
    let value=rig.settings(Some(f.set("select",raw)),None);
    return value.fold(fn(a)=>a.fold(fn(x)=>x.select,fn(unit)=>None),fn(error)=>None);
}
fn test_material_and_relighting_selectors_keep_the_same_entity_id_and_tags()->Bool {
    let raw=j.object([f.n("entity","-4"),f.text("part","guard"),f.text("tag","bronze"),f.text("prefab","door")]);
    let rule=stage(raw);
    let target=art.Target{..art.target(),entity:art.Label.Id(-4f64),part:"guard",tags:["bronze"],prefabs:["door"]};
    return rule==relight(raw) && rule.fold(fn(x)=>art.matches(x,target),fn(unit)=>false);
}
fn test_a_numeric_string_owner_does_not_match_a_numeric_object_in_either_pass()->Bool {
    let label=f.set("object",j.text("14"));
    let id=f.num("object","14");
    return relight(id)==stage(id) && relight(label)==stage(label) && stage(label)!=stage(id);
}
fn test_medium_and_mark_names_are_available_to_both_passes()->Bool {
    let raw=j.object([f.text("mediumKind","mist"),f.text("medium","falls"),f.text("mark","runes"),f.text("markLayer","edge")]);
    return stage(raw)!=None && stage(raw)==relight(raw);
}
