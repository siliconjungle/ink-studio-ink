module Studio.RenderSplatSceneTests;
import "std:json" as j;
import "../src/render_splat_scene.ink" as pass;
import "../src/render_splat_settings.ink" as settings;
import "../src/render_airflow.ink" as air;
import "../src/splats_frames.ink" as world;
import "render_splat_fixture.ink" as f;

// tests/animated-splat-fields.test.js:84. Use the same velocity-1 field
// and times, append after a real row, then supply controlled screen
// centers to cli/art-passes.js's motion predicate and row flip.
fn authored()->settings.Source {
    let a=f.testAsset(f.box(),f.noFade("1"),[f.number("wind","1")]);
    return settings.Source.Document(f.raw([a]));
}
fn scene()->world.World {
    let row:List<f32>=[0.1,0.4,0.2,1.0,0.04,0.0,0.0,255.0,0.04,0.0,0.04,0.0,0.0,0.0,0.0,0.0];
    return world.World{..world.world(row),rest:row};
}
fn prepare(id:u64,enable:Bool)->Result<pass.Program,String> {
    let mode=settings.Source.Document(j.boolean(enable));
    let wind=air.Field{..air.defaults(),fallback:air.velocity(1f64,0f64)};
    return pass.prepare(authored(),mode,wind,pass.Sources{field:id,emitter:1});
}
fn output(t:f64,id:u64)->Result<pass.Output,String> {
    let p=prepare(id,true)?;
    return pass.render(p,scene(),t,true);
}
fn packed(a:pass.Output)->Bool {
    let p:List<f32>=[0.20000000298023224,0.0,0.0,0.800000011920929,0.0402183011174202,0.0,0.0,
        8447.0,0.0402183011174202,0.0,0.0402183011174202,48.0];
    let data=a.scene.data;
    return length(data)==48 && data.take(16)==scene().data && data.drop(16).take(12)==p &&
        a.scene.rest==scene().rest && a.reference.baseCount==1;
}
fn test_open_air_wind_moves_the_splat_and_preserves_the_world_prefix_and_covariance()->Bool {
    return output(0.2f64,1).fold(fn(a)=>packed(a),fn(e)=>false);
}
fn screen(o:pass.Output)->pass.View {
    let x=o.scene.data.at_or(16,0.0);
    return pass.View{width:1,height:2,reference:o.reference,centers:[0.0,0.0,x*10.0,4.0,7.0,8.0]};
}
fn vectors(t:f64,id:u64)->Result<List<pass.Vector>,String> {
    let old=output(0.2f64,1)?;
    let now=output(t,id)?;
    return pass.pass(screen(now),screen(old),[0,1]);
}
fn pixels(t:f64,id:u64)->List<pass.Vector> {
    return vectors(t,id).fold(fn(q)=>q,fn(e)=>[]);
}
fn test_live_wind_motion_is_emitted_in_top_down_order()->Bool {
    return pixels(0.4f64,1)==[pass.Vector{dx:2.0,dy:0.0,valid:255},pass.Vector{dx:0.0,dy:0.0,valid:255}];
}
fn stale()->List<pass.Vector> {
    return [pass.Vector{dx:0.0,dy:0.0,valid:0},pass.Vector{dx:0.0,dy:0.0,valid:255}];
}
fn test_recycled_slot_is_invalid_even_when_the_new_center_equals_an_earlier_center()->Bool {
    return pixels(2.4f64,1)==stale() && pixels(0.4f64,2)==stale();
}
fn mask(a:pass.Output)->Bool {
    let q=screen(a);
    let other=pass.Reference{..q.reference,sources:pass.Sources{field:1,emitter:2}};
    let moved=pass.Reference{..q.reference,baseCount:0};
    let fewer=pass.View{..q,width:2};
    return pass.motion(q,q,2).valid==0 && pass.motion(q,fewer,1).valid==0 && pass.motion(q,q,-1).valid==0 &&
        pass.motion(q,pass.View{..q,reference:moved},1).valid==0 && pass.motion(q,pass.View{..q,reference:other},1).valid==0;
}
fn test_blank_births_invalid_owners_and_changed_emitters_cannot_reuse_motion()->Bool {
    return output(0.2f64,1).fold(fn(a)=>mask(a),fn(e)=>false);
}
fn hidden()->Result<pass.Output,String> {
    let p=prepare(1,false)?;
    return pass.render(p,scene(),0.2f64,true);
}
fn test_disabling_authored_fields_leaves_the_world_and_no_motion_sidecar()->Bool {
    return hidden().fold(fn(o)=>o.scene==scene() && o.reference.ids==None,fn(e)=>false);
}
