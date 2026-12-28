module Studio.RenderRelightReceiversTests;

import "std:json" as j;
import "../src/render_relight_rows.ink" as rows;
import "../src/render_relight_settings.ink" as lamp;
import "../src/render_relight_frame.ink" as light;
import "../src/render_shadow_art.ink" as art;
import "../src/render_stage_select.ink" as names;
import "../src/splats_frames.ink" as posed;
import "../src/rig.ink" as r;
import "render_material_fixture.ink" as f;
import "render_relight_fixture.ink" as a;

fn selection()->names.Selection {
    let objects=[art.Label.Text(""),art.Label.Text("left"),art.Label.Text("right")];
    return names.selection(art.Metadata{..art.unnamed(),objects:objects,objectIds:[1,2,0]});
}

fn configured(before:j.Json,after:j.Json)->Option<light.Rig> {
    let b=light.source(Some(before));
    return light.configure(b,light.source(Some(after)),light.timeline(0f64)).fold(fn(q)=>q,fn(issue)=>None);
}
fn carrier(d:Buffer<f32>,i:u32,flags:List<f32>)->Buffer<f32> {
    return d.set(16*i+3,if i==6 {0.0} else {1.0}).set(16*i+11,flags.at_or(i,0.0));
}
fn input()->rows.Scene {
    let flags:List<f32>=[0.0,31.5,64.0,256.0];
    let empty:Buffer<f32>=buffer_fill(12*16,0.0);
    let d=repeat(12,empty,fn(i)=>fn(s)=>carrier(s,i,flags));
    return rows.scene(posed.world(d.freeze()),selection());
}
fn point(i:u32)->rows.Pose {
    let y=if i==4 {-30f64} else {if i==5 {-30.1f64} else {0f64}};
    let normal:Option<r.Point>=if i==7 {None} else {Some(r.identity().z)};
    return rows.Pose{position:r.point(0f64,y,0f64),normal:normal};
}
fn bounded(s:rows.Scene,plan:Option<light.Rig>)->Option<List<f32>> {
    return rows.rows(s,plan,fn(i)=>point(i),buffer_fill(48,-9.0));
}
// ee23e527 splat-relighting.js rows with .02 -> 4 ambient. Slot 1 rounds
// to the emissive flag. Slot 4 is at the accepted lower Y boundary.
fn test_coverage_requires_a_visible_solid_with_a_normal_and_keeps_the_exact_lower_boundary()->Bool {
    let high=configured(f.num("ambient","0.02"),f.num("ambient","4"));
    let actual=bounded(input(),high).fold(fn(x)=>x,fn(unit)=>[]);
    let on:List<f32>=[4.0,4.0,4.0,1.0];
    let skip:List<f32>=buffer_fill(12,0.0).freeze();
    let group=on.concat(skip);
    return actual==group.concat(group).concat(on).concat(on).concat(on).concat(on);
}
// The upstream settings API accepts false. Its JS array indexing on
// false?.color[k] throws for a live row. A disabled typed source supplies
// no directional energy, so an ambient edit still reaches that row.
fn test_explicitly_disabled_lights_leave_ambient_under_live_control()->Bool {
    let raw=j.object([f.member("sun",j.boolean(false)),f.n("ambient","0.02")]);
    let high=configured(raw,f.num("ambient","4"));
    let actual=bounded(input(),high).fold(fn(x)=>x,fn(unit)=>[]);
    return actual.take(4)==[4.0,4.0,4.0,1.0];
}
fn lampAt(i:u32)->lamp.Lamp {
    let label=if i==31 {"left"} else {"missing"};
    let rule=art.Rule{fields:[art.text("object",label)]};
    return lamp.Lamp{at:r.point(-0.85f64,0f64,0f64),reach:4f64,reach2:16f64,intensity:1f64,
        color:r.point(128f64/255f64,1f64,0f64),select:Some(rule)};
}
fn test_the_thirty_second_lamp_keeps_its_own_selector_and_near_center_gain()->Bool {
    let initial:Buffer<lamp.Lamp>=Buffer.empty();
    let points=repeat(32,initial,fn(i)=>fn(xs)=>xs.push(lampAt(i)));
    let lights=light.Rig{..rows.disabled(),ambient:0.45f64,referenceAmbient:0.45f64,strength:1f64,lamps:points.freeze()};
    let s=rows.scene(a.plates(),selection());
    let actual=rows.render(s,Some(lights),7f64,Buffer.empty()).fold(fn(x)=>x,fn(unit)=>[]);
    return actual==[1.4544650316238403,1.7950549125671387,1.0,1.0,1.0,1.0,1.0,0.0,0.0,0.0,0.0,0.0];
}
fn namespaced()->names.Selection {
    let item=art.Target{..art.target(),part:"edge",tags:["blue"],prefabs:["left-pair"],mark:"stripe",markLayer:"paint"};
    let base=selection();
    let header=art.Metadata{..base.meta,targets:[art.target(),item],targetIds:[1,0,0]};
    let medium=names.Medium{name:"tank",kind:"ink"};
    return names.Selection{..base,meta:header,media:[names.unnamed(),medium]};
}
fn test_target_and_medium_tables_share_the_same_index_as_tags_and_surface_marks()->Bool {
    let target=j.object([f.text("part","edge"),f.text("tag","blue"),f.text("prefab","left-pair"),
        f.text("medium","tank"),f.text("mediumKind","ink"),f.text("mark","stripe"),f.text("markLayer","paint")]);
    let q=configured(f.set("select",target),f.num("ambient","1.8"));
    let world=rows.scene(a.plates(),namespaced());
    let actual=rows.render(world,q,7f64,Buffer.empty()).fold(fn(x)=>x,fn(unit)=>[]);
    return actual==[2.0,2.0,2.0,1.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0];
}
fn near(strength:String)->Option<List<f32>> {
    let change=j.object([f.n("ambient","1.8"),f.n("strength",strength)]);
    return rows.render(rows.scene(a.plates(),selection()),configured(j.boolean(true),change),7f64,Buffer.empty());
}
fn test_one_part_per_million_is_not_active_until_the_threshold_is_exceeded()->Bool {
    let b=near("0.000002").fold(fn(x)=>x,fn(unit)=>[]);
    return near("0.000001")==None && b.take(4)==[1.0000020265579224,1.0000020265579224,1.0000020265579224,1.0];
}
fn test_absent_rig_empty_world_and_undersized_data_return_no_light_table()->Bool {
    let s=input();
    let q=configured(j.boolean(true),f.num("ambient","1.8"));
    return bounded(s,None)==None && bounded(rows.Scene{..s,count:0},q)==None && bounded(rows.Scene{..s,count:13},q)==None;
}

fn test_explicit_false_and_ambient_changes_keep_the_local_lamp_and_non_emissive_receivers()->Bool {
    let patch=j.object([f.member("sun",j.boolean(false)),f.n("ambient","1.8")]);
    let q=configured(a.rig(),patch);
    let state=rows.scene(a.plates(),selection());
    let actual=rows.render(state,q,7f64,Buffer.empty()).fold(fn(table)=>table,fn(unit)=>[]);
    // Compare with the pinned no-environment-sun response to the same
    // point lamp and ambient. Explicit false crashes in that JS build.
    return actual==[2.1172642707824707,2.056016445159912,2.056016445159912,1.0,2.0,2.0,2.0,1.0,0.0,0.0,0.0,0.0];
}
