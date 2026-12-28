module Studio.RenderRelightRowsTests;

import "std:json" as j;
import "../src/render_relight_rows.ink" as rows;
import "../src/render_relight_frame.ink" as light;
import "../src/render_celestial_tracks.ink" as sky;
import "../src/render_shadow_art.ink" as art;
import "../src/render_stage_select.ink" as names;
import "../src/rig.ink" as r;
import "render_material_fixture.ink" as f;
import "render_relight_fixture.ink" as a;

// Pinned tests/splat-relighting.test.js plates, SplatFrames.create(w,7)
// and SplatRelighting.rows. Compare every emitted gain and active bit.
fn selection()->names.Selection {
    let objects=[art.Label.Text(""),art.Label.Text("left"),art.Label.Text("right")];
    return names.selection(art.Metadata{..art.unnamed(),objects:objects,objectIds:[1,2,0]});
}

fn scene()->rows.Scene {return rows.scene(a.plates(),selection());}
fn sample(s:rows.Scene,base:light.Source,override:light.Source,time:f64)->Option<List<f32>> {
    let rig=light.configure(base,override,light.timeline(time)).fold(fn(q)=>q,fn(issue)=>None);
    return rows.render(s,rig,7f64,buffer_fill(12,99.0));
}
fn run(s:rows.Scene,raw:j.Json)->Option<List<f32>> {
    return sample(s,light.source(Some(a.rig())),light.source(Some(raw)),0f64);
}
fn captured(raw:j.Json)->List<f32> {
    return run(scene(),raw).fold(fn(a0)=>a0,fn(unit)=>[]);
}
fn left()->List<f32> {
    return [1.2177059650421143,1.1077922582626343,1.1077922582626343,1.0,1.0,1.0,1.0,0.0,0.0,0.0,0.0,0.0];
}
fn right()->List<f32> {
    return [1.0,1.0,1.0,0.0,1.2177059650421143,1.1077922582626343,1.1077922582626343,1.0,0.0,0.0,0.0,0.0];
}
fn test_shift_the_named_lamp_between_the_original_plates()->Bool {
    return captured(j.boolean(true))==left() && captured(a.shifted())==right();
}
fn test_removing_the_lamp_or_restricting_it_to_the_unlit_target_returns_no_table()->Bool {
    return run(scene(),a.lights(j.null()))==None && run(scene(),a.mask("right"))==None &&
        run(scene(),j.boolean(false))==None && captured(a.mask("left"))==left();
}
fn test_mixing_directional_and_point_light_applies_relative_strength_after_the_square_root()->Bool {
    let sunlight=j.object([f.member("direction",f.rgb("-0.1","0.25","0.95")),f.text("color","#c41816"),f.n("intensity","0.9")]);
    let raw=j.object([f.member("sun",sunlight),f.n("ambient","0.1"),f.n("strength","0.5")]);
    return captured(raw)==[1.2389225959777832,0.8970288038253784,0.8922485709190369,1.0,
        1.1521538496017456,0.8175389170646667,0.8115413784980774,1.0,0.0,0.0,0.0,0.0];
}
fn day(time:f64)->Option<List<f32>> {
    let base=light.Source{relighting:Some(j.boolean(true)),celestialTracks:Some(sky.Source.Document(a.sky()))};
    return sample(scene(),base,light.source(None),time);
}
fn both(gain:f32)->List<f32> {return [gain,gain,gain,1.0,gain,gain,gain,1.0,0.0,0.0,0.0,0.0];}
fn test_advancing_sky_time_only_changes_the_receivers_without_touching_the_emissive_marker()->Bool {
    return day(0f64)==None && day(2f64)==Some(both(0.8268989324569702)) &&
        day(4f64)==Some(both(0.5691108703613281));
}
fn test_an_animated_pose_can_swap_the_receivers_or_hide_them_with_zero_alpha()->Bool {
    let positions=[r.point(0.85f64,0f64,0f64),r.point(-0.85f64,0f64,0f64),r.zero()];
    let reversed=rows.Live{positions:positions,alpha:[3.0,3.0,3.0]};
    let hidden=rows.Live{..reversed,alpha:[3.0,0.0,3.0]};
    return run(rows.Scene{..scene(),live:Some(reversed)},j.boolean(true))==Some(right()) &&
        run(rows.Scene{..scene(),live:Some(hidden)},j.boolean(true))==None;
}
fn test_the_whole_rig_selector_skips_non_matching_rows_even_with_different_ambient()->Bool {
    let raw=j.object([f.n("ambient","1.8"),f.member("select",a.target("right"))]);
    return captured(raw)==[0.0,0.0,0.0,0.0,2.0,2.0,2.0,1.0,0.0,0.0,0.0,0.0];
}
