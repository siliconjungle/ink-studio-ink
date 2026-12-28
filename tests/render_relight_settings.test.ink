module Studio.RenderRelightSettingsTests;

import "std:json" as j;
import "../src/render_relight_settings.ink" as l;
import "../src/portauthor_document.ink" as d;
import "../src/rig.ink" as r;
import "render_material_fixture.ink" as f;
import "render_relight_fixture.ink" as a;

fn lamps(q:Option<l.Settings>)->List<l.Lamp> {return q.fold(fn(x)=>x.lamps,fn(unit)=>[]);}
fn rejected(raw:j.Json)->Bool {return l.settings(Some(raw),None).fold(fn(x)=>false,fn(issue)=>true);}
fn test_default_and_disabled_cases_do_not_allocate_a_rig()->Bool {
    return l.settings(None,None)==Ok(None) && l.settings(Some(j.boolean(false)),None)==Ok(None) &&
        l.settings(Some(j.number("1")),Some(j.boolean(false)))==Ok(None) &&
        a.value(j.boolean(false),j.boolean(true))!=None;
}
fn test_a_position_patch_inherits_the_named_light_color_range_and_power()->Bool {
    return lamps(a.value(a.rig(),j.boolean(true)))==[a.point(-0.85f64)] &&
        lamps(a.value(a.rig(),a.shifted()))==[a.point(0.85f64)] && lamps(a.value(a.rig(),a.lights(j.null())))==[];
}
fn test_the_original_invalid_point_light_name_for_a_color_is_rejected()->Bool {
    let bad=a.lights(j.object([f.member("at",f.rgb("1","2","3")),f.text("color","red")]));
    return l.settings(Some(bad),None)==Err("A relight color needs #rrggbb");
}
fn test_deleting_and_appending_lamps_preserves_the_untouched_insertion_order()->Bool {
    let extra=d.overlay(a.key(),[f.member("at",f.rgb("3","0","1"))]);
    let initial=f.set("lights",j.object([f.member("key",a.key()),f.member("extra",extra)]));
    let patch=f.set("lights",j.object([f.member("key",j.null()),f.member("other",a.key())]));
    return lamps(a.value(initial,patch))==[a.point(3f64),a.point(-0.85f64)] &&
        lamps(a.value(a.rig(),a.lights(f.set("enabled",j.boolean(false)))))==[] &&
        lamps(a.value(a.rig(),a.lights(f.num("intensity","0"))))==[];
}
fn test_selector_numbers_are_only_valid_for_object_material_and_entity()->Bool {
    return a.value(a.rig(),a.mask("right"))!=None && a.value(a.rig(),a.lights(f.set("select",f.num("entity","-4"))))!=None &&
        rejected(f.set("select",f.num("part","4"))) && rejected(f.set("select",j.object([]))) &&
        rejected(f.set("select",f.set("object",j.text("   ")))) && rejected(f.set("select",f.num("material","0.5")));
}
fn test_bad_ambient_strength_and_light_overrides_fail_even_if_disabled_by_intensity()->Bool {
    let dark=d.overlay(a.key(),[f.n("intensity","0"),f.n("range","0")]);
    return rejected(a.lights(dark)) && rejected(f.num("ambient","0.0199")) && rejected(f.num("strength","1.01")) &&
        rejected(f.num("referenceTime","1000000001")) && rejected(f.set("sun",j.boolean(true))) &&
        rejected(a.lights(f.set("at",f.rgb("1","NaN","2")))) && rejected(a.lights(j.null())) &&
        rejected(f.set("sun",f.set("direction",f.rgb("0","0","0"))));
}
fn test_live_sun_and_weight_leave_the_baked_reference_untouched()->Bool {
    let before=j.object([f.n("ambient","0.2"),f.member("sun",j.boolean(false))]);
    let sunlight=j.object([f.member("direction",f.rgb("0","3","4")),f.n("intensity","2")]);
    let after=j.object([f.n("ambient","2"),f.member("sun",sunlight),f.n("strength","0.25"),f.n("referenceTime","-1")]);
    let sun=l.Sun{direction:r.point(0f64,0.6f64,0.8f64),color:l.white(),intensity:2f64};
    return a.value(before,after)==Some(l.Settings{ambient:2f64,referenceAmbient:0.2f64,sun:l.Source.Directional(sun),
        referenceSun:l.Source.Disabled,referenceTime: -1f64,strength:0.25f64,lamps:[],select:None});
}
fn many(n:u32)->j.Json {
    let first:Buffer<j.Member>=Buffer.empty();
    let off=d.overlay(a.key(),[f.member("enabled",j.boolean(false))]);
    let all=repeat_until(n,first,fn(out)=>false,fn(i)=>fn(out)=>out.push(f.member(d.token(f64_from_u32(i)),off)));
    return f.set("lights",j.object(all.freeze()));
}
fn test_rig_capacity_is_measured_after_deletions_but_before_disabled_lights_are_filtered()->Bool {
    let larger=many(33);
    let drop=f.set("lights",f.set("32",j.null()));
    return rejected(larger) && a.value(larger,drop)!=None && lamps(a.value(many(32),j.boolean(true)))==[];
}
