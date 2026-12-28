module Studio.RenderRelightSceneTests;

import "std:json" as j;
import "../src/render_relight_rows.ink" as rows;
import "../src/render_relight_frame.ink" as light;
import "../src/render_relight_scene.ink" as scene;
import "../src/render_shadow_art.ink" as art;
import "../src/render_stage_select.ink" as names;
import "../src/render_material_bindings.ink" as live;
import "../src/render_material.ink" as mat;
import "../src/render_optical_frame.ink" as optic;
import "../src/surface_look.ink" as look;
import "../src/splats_frames.ink" as posed;
import "../src/rig.ink" as r;
import "render_material_fixture.ink" as f;
import "render_relight_fixture.ink" as a;

fn selection()->names.Selection {
    let objects=[art.Label.Text(""),art.Label.Text("left"),art.Label.Text("right")];
    return names.selection(art.Metadata{..art.unnamed(),objects:objects,objectIds:[1,2,0]});
}

fn camera()->scene.Camera {
    let lens=optic.Camera{eye:r.point(-0.85f64,0f64,4f64),ortho:true,viewZ:r.identity().z};
    return scene.Camera{time:7f64,timeline:light.timeline(0f64),lens:lens};
}
fn tables(state:scene.Scene,change:j.Json)->scene.Tables {
    let config=light.prepare(light.source(Some(a.rig())),light.source(Some(change))).fold(fn(q)=>q,fn(issue)=>None);
    let absent=scene.Tables{relight:None,optical:None};
    return scene.render(state,config,camera(),scene.storage()).fold(fn(x)=>x,fn(error)=>absent);
}
fn original()->scene.Scene {return scene.scene(live.world(a.plates(),[]),selection());}
// The builder's alternating red and blue fineTile rows, captured from
// tests/splat-relighting.test.js plates. UV is resolved in screen space.
fn fine()->scene.Fine {
    let data:List<f32>=[794818.0,794818.0,794818.0,794818.0,0.47999998927116394,0.0,0.0,6316128.0,0.0,0.47999998927116394,0.0,2.0];
    return scene.Fine{data:data.concat(data),palette:[0,0x606060,0x702a2a,0x2a2a70,0x207720]};
}
fn projection(x:f64)->scene.Projection {
    return scene.Projection{x:r.identity().x,y:r.identity().y,scale:1f64,dx:x,dy:0f64,weight:1f64};
}
fn texel(t:scene.Tables,x:f64)->r.Point {
    let rgb=scene.fine(fine(),0,6316128.0,projection(x),r.zero());
    return scene.relight(t,0,rgb);
}
fn close(p:r.Point,x:f64,y:f64,z:f64)->Bool {
    return f.close(p.x,x) && f.close(p.y,y) && f.close(p.z,z);
}
fn test_two_baked_fine_colors_receive_the_same_left_plate_gain_in_display_order()->Bool {
    let t=tables(original(),j.boolean(true));
    let red=texel(t,-0.35f64);
    let blue=texel(t,-0.12f64);
    return close(red,0.5348355611165364f64,0.18245990136090445f64,0.18245990136090445f64) &&
        close(blue,0.20056333541870117f64,0.18245990136090445f64,0.4865597369624119f64);
}
fn test_lamp_removal_moving_away_or_targeting_the_other_plate_keeps_the_original_fine_texels()->Bool {
    let state=original();
    let removed=tables(state,a.lights(j.null()));
    let moved=tables(state,a.shifted());
    let excluded=tables(state,a.mask("right"));
    return removed.relight==None && moved.relight!=None && excluded.relight==None &&
        texel(moved,-0.35f64)==texel(removed,-0.35f64) && texel(moved,-0.12f64)==texel(excluded,-0.12f64) &&
        state.world.geometry.data==a.plates().data && state.world.geometry.normals==a.plates().normals;
}
fn test_relight_clips_only_after_the_gain_and_does_not_recolor_the_emissive_slot()->Bool {
    let t=tables(original(),j.boolean(true));
    let marker=r.point(32f64/255f64,119f64/255f64,32f64/255f64);
    return scene.relight(t,0,r.point(0.94f64,0.95f64,0.98f64))==r.point(1f64,1f64,1f64) &&
        scene.relight(t,2,marker)==marker;
}
fn test_a_stale_palette_key_or_an_edge_on_tile_leaves_the_surface_color_alone()->Bool {
    let input=r.point(1f64,0.2f64,0.1f64);
    let edge=scene.Projection{..projection(0f64),scale:0f64};
    return scene.fine(fine(),0,0.0,projection(0f64),input)==input && scene.fine(fine(),1,6316128.0,edge,input)==input;
}
fn controlled()->live.World {
    let surface=f.set("id",j.text("plaque"));
    let raw=j.object([f.member("controls",f.num("roughness","0.2")),f.member("surface",surface)]);
    let doc=mat.resolve(raw,mat.options()).fold(fn(x)=>x,fn(issue)=>j.null());
    let item=look.Surface{settings:f.at(doc,"surface"),facingRamp:None};
    let ids:List<f32>=buffer_fill(24,0.0).set(0,1.0).freeze();
    let plate=posed.World{..a.plates(),surfaceData:ids};
    return live.world(plate,[item]);
}
fn edited()->live.World {
    let dry=controlled();
    let patch=j.object([f.n("transmission","0.6"),f.n("metalness","0.3")]);
    return live.update(dry,1,patch,false).fold(fn(q)=>q.world,fn(issue)=>dry);
}
fn named()->j.Json {return f.set("select",f.set("surface",j.text("plaque")));}
fn test_the_named_surface_uses_the_updated_slab_after_relative_lighting()->Bool {
    let current=scene.scene(edited(),selection());
    let t=tables(current,named());
    let incoming=scene.Fragment{rgb:r.point(0.5f64,0.3f64,0.2f64),alpha:0.8f64};
    let first=scene.shade(t,0,incoming);
    return current.world.materialRevision==1 && t.relight!=None && t.optical!=None &&
        close(first.rgb,0.6350692788315229f64,0.3770871664943698f64,0.27373281987921416f64) &&
        f.close(first.alpha,0.4774399757385254f64) && scene.shade(t,1,incoming)==incoming;
}
fn test_moving_the_live_centers_updates_the_light_without_changing_the_material_rows()->Bool {
    let current=scene.scene(edited(),selection());
    let shifted=rows.Live{positions:[r.point(3f64,0f64,0f64),r.zero(),r.zero()],alpha:[1.0,0.0,0.0]};
    let off=tables(scene.Scene{..current,live:Some(shifted)},named());
    let previous=tables(current,named());
    return off.relight==None && previous.relight!=None && off.optical==previous.optical && previous.optical!=None;
}
